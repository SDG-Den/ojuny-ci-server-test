{
  config,
  lib,
  pkgs,
  ...
}:

let
  reaper = pkgs.writeShellApplication {
    name = "ojuny-hydra-queue-reaper";
    runtimeInputs = [ pkgs.postgresql ];
    text = ''
      set -euo pipefail

      queued_hours="''${1:-6}"

      psql -d hydra -v ON_ERROR_STOP=1 -v queued_hours="$queued_hours" <<'SQL'
      WITH stale AS (
        SELECT b.id, b.jobset_id
        FROM Builds b
        WHERE b.finished = 0
          AND b.isCurrent = 0
          AND b.timestamp < extract(epoch FROM now())::bigint - (:'queued_hours'::bigint * 3600)
          AND EXISTS (
            SELECT 1
            FROM JobsetEvalMembers m
            JOIN JobsetEvals e ON e.id = m.eval
            WHERE m.build = b.id
              AND e.id < (SELECT max(id) FROM JobsetEvals WHERE jobset_id = e.jobset_id)
          )
      ),
      cancelled AS (
        UPDATE Builds
        SET finished = 1,
            isCachedBuild = 0,
            buildStatus = 4,
            startTime = extract(epoch FROM now())::bigint,
            stopTime = extract(epoch FROM now())::bigint
        WHERE id IN (SELECT id FROM stale)
        RETURNING id, jobset_id, job, timestamp
      ),
      forced AS (
        UPDATE Jobsets
        SET triggerTime = extract(epoch FROM now())::bigint,
            forceEval = true
        WHERE id IN (SELECT DISTINCT jobset_id FROM cancelled)
        RETURNING id, project, name
      )
      SELECT
        (SELECT count(*) FROM cancelled) AS cancelled_builds,
        (SELECT count(*) FROM forced) AS forced_jobsets;
SQL
    '';
  };

  force-eval = pkgs.writeShellApplication {
    name = "ojuny-hydra-force-eval";
    runtimeInputs = [ pkgs.postgresql ];
    text = ''
      set -euo pipefail

      if [ "$#" -eq 0 ]; then
        echo "usage: ojuny-hydra-force-eval <jobset>..." >&2
        exit 1
      fi

      for jobset in "$@"; do
        case "$jobset" in
          "" | *[!A-Za-z0-9._-]*)
            echo "invalid jobset name: $jobset" >&2
            exit 1
            ;;
        esac

        psql -d hydra -v ON_ERROR_STOP=1 -v jobset="$jobset" <<'SQL'
        UPDATE Jobsets
        SET triggerTime = extract(epoch FROM now())::bigint,
            forceEval = true
        WHERE project = 'ojuny' AND name = :'jobset';
SQL
      done
    '';
  };

  force-all = pkgs.writeShellApplication {
    name = "ojuny-hydra-force-all";
    runtimeInputs = [ pkgs.postgresql ];
    text = ''
      set -euo pipefail

      psql -d hydra -v ON_ERROR_STOP=1 <<'SQL'
      BEGIN;
      CREATE TEMP TABLE failed_builds ON COMMIT DROP AS
      SELECT b.id
      FROM Builds b
      WHERE b.isCurrent = 1
        AND b.finished = 1
        AND b.buildStatus IS DISTINCT FROM 0;

      UPDATE JobsetEvals
      SET nrsucceeded = NULL
      WHERE id IN (
        SELECT DISTINCT m.eval
        FROM JobsetEvalMembers m
        JOIN failed_builds f ON f.id = m.build
      );

      DELETE FROM FailedPaths
      WHERE path IN (
        SELECT bo.path
        FROM BuildOutputs bo
        JOIN failed_builds f ON f.id = bo.build
        WHERE bo.path IS NOT NULL
        UNION
        SELECT bso.path
        FROM BuildStepOutputs bso
        JOIN BuildSteps bs ON bs.build = bso.build AND bs.stepnr = bso.stepnr
        JOIN failed_builds f ON f.id = bs.build
        WHERE bso.path IS NOT NULL
      );

      WITH restarted AS (
        UPDATE Builds
        SET finished = 0,
            isCachedBuild = 0
        WHERE id IN (SELECT id FROM failed_builds)
        RETURNING id
      ),
      forced AS (
        UPDATE Jobsets
        SET triggerTime = extract(epoch FROM now())::bigint,
            forceEval = true
        WHERE project = 'ojuny'
        RETURNING id
      )
      SELECT
        (SELECT count(*) FROM restarted) AS restarted_builds,
        (SELECT count(*) FROM forced) AS forced_jobsets;
      COMMIT;
      SQL
    '';
  };

  health = pkgs.writeShellApplication {
    name = "ojuny-hydra-queue-health";
    runtimeInputs = [ pkgs.postgresql ];
    text = ''
      set -euo pipefail

      queued_hours="''${1:-6}"
      stale=$(
        psql -d hydra -v ON_ERROR_STOP=1 -v queued_hours="$queued_hours" -At -F ' ' <<'SQL'
        SELECT DISTINCT b.timestamp, b.id, j.project || ':' || j.name, b.job, m.eval
        FROM Builds b
        JOIN Jobsets j ON j.id = b.jobset_id
        JOIN JobsetEvalMembers m ON m.build = b.id
        WHERE b.finished = 0
          AND b.isCurrent = 0
          AND b.timestamp < extract(epoch FROM now())::bigint - (:'queued_hours'::bigint * 3600)
          AND m.eval < (SELECT max(id) FROM JobsetEvals WHERE jobset_id = b.jobset_id)
        ORDER BY b.timestamp, b.id;
SQL
      )

      if [ -n "$stale" ]; then
        echo "stale queued builds:" >&2
        printf '%s\n' "$stale" >&2
        exit 1
      fi

      echo "no builds queued longer than ''${queued_hours}h in older evaluations"
    '';
  };
in
{
  config = lib.mkIf config.ci.hydra.enable {
    environment.systemPackages = [
      reaper
      force-eval
      force-all
      health
    ];

    systemd.services.ojuny-hydra-queue-reaper = {
      description = "Cancel stale queued Hydra builds and force a new evaluation";
      after = [
        "hydra-init.service"
        "postgresql.service"
      ];
      requires = [
        "hydra-init.service"
        "postgresql.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        User = "hydra";
        Group = "hydra";
        ExecStart = "${reaper}/bin/ojuny-hydra-queue-reaper 6";
      };
    };

    systemd.timers.ojuny-hydra-queue-reaper = {
      description = "Hourly Hydra stale-queue check";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "hourly";
        Persistent = true;
        RandomizedDelaySec = "5min";
        AccuracySec = "1min";
        Unit = "ojuny-hydra-queue-reaper.service";
      };
    };
  };
}
