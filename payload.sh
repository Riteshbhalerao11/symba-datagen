#!/bin/bash
# payload.sh - per-task payload, launched once per SLURM task by:
#     srun --ntasks=$NUM_JOBS ... bash "$PAYLOAD"
#
# Theory-agnostic: BINARY, directories, TAG, and physics args arrive via
# exported environment from the batch script, and anything theory-specific
# for the container (e.g. QCD's gluon filters) is passed through the generic
# EXTRA_ENV_ARGS string -- so one copy of this file serves QED, QCD, and EW
# and never needs editing when a theory adds knobs.
#
# Responsibilities:
#   * resume: exit immediately if this index already has a .done marker
#   * run the container in its own process group (setsid)
#   * SIGTERM (preemption): stop the container cleanly; Slurm requeues
#     the job automatically because of #SBATCH --requeue
#   * SIGUSR1 (walltime approaching, from --signal=USR1@120): stop the
#     container, requeue the job exactly once (atomic mkdir election),
#     exit 0
#   * write the .done marker only on a clean (exit 0) container run
set -uo pipefail

IDX=$SLURM_PROCID
DONE="$DONE_DIR/$TAG.$IDX.done"

if [ -f "$DONE" ]; then
    echo "[task $IDX] already complete, skipping"
    exit 0
fi

pid=""

term_handler() {
    [ -n "$pid" ] && kill -TERM -- "-$pid" 2>/dev/null || true
}

usr1_handler() {
    [ -n "$pid" ] && kill -TERM -- "-$pid" 2>/dev/null || true
    # One requeue per run: atomic mkdir is the election. Keyed by restart
    # count so the NEXT run can requeue again if it also times out.
    if mkdir "$DONE_DIR/.requeue.$SLURM_JOB_ID.${SLURM_RESTART_COUNT:-0}" 2>/dev/null; then
        echo "[task $IDX] walltime limit approaching: requeueing job $SLURM_JOB_ID"
        scontrol requeue "$SLURM_JOB_ID" || true
    fi
    exit 0
}

trap term_handler TERM
trap usr1_handler USR1

# Theory-specific container env vars (e.g. QCD's gluon filters) arrive as a
# ready-made argument string in EXTRA_ENV_ARGS ("--env NAME=VALUE ..."),
# defined by the batch script. Intentionally unquoted below so it word-splits
# into arguments; when unset/empty it contributes nothing.
setsid podman-hpc run --rm \
    -v "$BUILD_DIR":/build \
    -v "$OUTPUT_DIR":/output \
    --env FIXED_DEPTH="$M" \
    --env FILE_SUFFIX="${FILE_SUFFIX:-}" \
    ${EXTRA_ENV_ARGS:-} \
    "$CONTAINER" \
    bash -c "/build/$BINARY $NUM_IN $NUM_OUT $ORDER $IDX" & pid=$!

wait "$pid"
status=$?

if [ "$status" -eq 0 ]; then
    touch "$DONE"
    echo "[task $IDX] complete"
else
    # No marker: the requeued job reruns this index. With the checkpointing
    # binary it resumes from <outputfile>.ckpt; without it, the output file
    # is reopened with truncation and the index restarts cleanly from zero.
    echo "[task $IDX] exited with status $status - no marker written"
fi
exit "$status"
