#!/bin/bash
#SBATCH -A m4392
#SBATCH -C cpu
#SBATCH -q regular
#SBATCH -N 2
#SBATCH --ntasks-per-node=25
#SBATCH --cpus-per-task=2
#SBATCH -t 10:00:00
#SBATCH --requeue
#SBATCH --signal=USR1@120
#SBATCH --open-mode=append
#SBATCH --output=/pscratch/sd/e/ereinha/logs/slurm-%j.out
#SBATCH --error=/pscratch/sd/e/ereinha/logs/slurm-%j.out
#SBATCH --mail-user=YOUR_EMAIL@example.com
#SBATCH --mail-type=ALL

# Timeout/requeue flow: --signal=USR1@120 delivers USR1 to every payload
# task 120 s before the walltime limit. Payloads stop their containers, one
# of them requeues the job (atomic mkdir election in payload.sh), and the
# requeued run -- same job id -- skips indices with .done markers and
# resumes unfinished indices from their <outputfile>.ckpt checkpoints.
# Sizing: 2 nodes x 25 tasks = 50 slots for the 49 QCD indices at ~20 GB
# per task. If sstat shows MaxRSS creeping past ~18 GB, go to -N 3 with
# --ntasks-per-node=17 (~30 GB per task).

echo "slurm job id: $SLURM_JOB_ID (restart ${SLURM_RESTART_COUNT:-0})"

# ------------------------- QCD configuration --------------------------------
export SRC_DIR=/pscratch/sd/e/ereinha/SYMBA/data-gen/qcd_dir      # adjust
export BINARY=qcd_general_diag
N_PARTICLES=7   # size of `lis` in qcd_general_diag.cpp -- NOT 10; indices
                # beyond 7^M wrap modulo 7 and duplicate lower indices
# Gluon caps, read only by the patched QCD binary. For the optional
# gluon-rich second pass use "--env MIN_GLUONS_OUT=3" here instead, submit
# with FILE_SUFFIX=-3g exported, and use far fewer tasks per node.
export EXTRA_ENV_ARGS="--env MAX_GLUONS_IN=2 --env MAX_GLUONS_OUT=2"
# -----------------------------------------------------------------------------

export OUTPUT_DIR=$SCRATCH/SYMBA/data-gen/output
export CONTAINER=marty-container:latest
export NUM_IN=2
export NUM_OUT=2
export ORDER=TreeLevel
export PAYLOAD=/pscratch/sd/e/ereinha/SYMBA/data-gen/payload.sh   # adjust
export M=2
export FILE_SUFFIX=${FILE_SUFFIX:-}

NUM_JOBS=$(( N_PARTICLES ** M ))
export TAG="${BINARY}_${NUM_IN}to${NUM_OUT}_${ORDER}${FILE_SUFFIX}"
export BUILD_DIR=$SRC_DIR/build-$SLURM_JOB_ID   # same id across requeues -> build reused
export DONE_DIR=$OUTPUT_DIR/done

if [ "$N_PARTICLES" -le 0 ]; then
  echo "ERROR: N_PARTICLES must be set to the size of lis in ${BINARY}.cpp" >&2
  exit 1
fi
SLOTS=$(( SLURM_JOB_NUM_NODES * SLURM_NTASKS_PER_NODE ))
if [ "$NUM_JOBS" -gt "$SLOTS" ]; then
  echo "ERROR: NUM_JOBS=$NUM_JOBS exceeds allocated task slots=$SLOTS;" \
       "raise -N and/or --ntasks-per-node" >&2
  exit 1
fi

mkdir -p "$BUILD_DIR" "$OUTPUT_DIR" "$DONE_DIR"

if [ ! -x "$BUILD_DIR/$BINARY" ]; then
  echo "Building $BINARY once in $BUILD_DIR ..."
  podman-hpc run --rm \
    -v "$SRC_DIR":/src:ro \
    -v "$BUILD_DIR":/build \
    "$CONTAINER" \
    bash -c "cd /build && cmake /src && make -j16"
fi

if [ ! -x "$BUILD_DIR/$BINARY" ]; then
  echo "ERROR: build failed - $BUILD_DIR/$BINARY missing" >&2
  exit 1
fi

echo "Launching $NUM_JOBS tasks across $SLURM_JOB_NUM_NODES node(s)"
srun --ntasks="$NUM_JOBS" --cpus-per-task=2 --cpu-bind=cores --kill-on-bad-exit=0 bash "$PAYLOAD"

NDONE=$(find "$DONE_DIR" -name "$TAG.*.done" | wc -l)
echo "$NDONE / $NUM_JOBS indices complete"
if [ "$NDONE" -eq "$NUM_JOBS" ]; then
  rm -rf "$BUILD_DIR"
  rmdir "$DONE_DIR"/.requeue."$SLURM_JOB_ID".* 2>/dev/null
  echo "ALL DONE"
fi

# Keep the batch step alive briefly so a just-issued requeue settles cleanly.
sleep 120
