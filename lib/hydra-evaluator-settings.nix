{ lib, evaluatorMemory }:
{
  allow_import_from_derivation = true;
  max_concurrent_evals = 1;
}
// lib.optionalAttrs (evaluatorMemory > 0) {
  evaluator_max_memory_size = evaluatorMemory;
}
