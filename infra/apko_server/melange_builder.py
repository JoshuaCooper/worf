import os
import subprocess
import tempfile
import threading
import uuid
from concurrent.futures import ThreadPoolExecutor

from flask import Blueprint, jsonify, request

# ---------------------------------------------------------------------------
# Blueprint
# ---------------------------------------------------------------------------
melange_bp = Blueprint("melange_builder", __name__, url_prefix="/melange")

# ---------------------------------------------------------------------------
# Config
# ---------------------------------------------------------------------------
PACKAGES_DIR  = os.environ.get("MELANGE_PACKAGES_DIR",  "/app/packages")
KEYS_DIR      = os.environ.get("MELANGE_KEYS_DIR",      "/app/keys")
PIPELINES_DIR = os.environ.get("MELANGE_PIPELINES_DIR", "/app/pipelines")
SIGNING_KEY   = os.path.join(KEYS_DIR, "melange.rsa")
MAX_WORKERS   = int(os.environ.get("MELANGE_MAX_WORKERS", 2))

# Wolfi packages don't embed repos/keyring in the YAML — they rely on these
# being passed via flags at build time.
WOLFI_REPO    = os.environ.get("WOLFI_REPO",    "https://packages.wolfi.dev/os")
WOLFI_KEYRING = os.environ.get("WOLFI_KEYRING", "https://packages.wolfi.dev/os/wolfi-signing.rsa.pub")

# ---------------------------------------------------------------------------
# Job store
# ---------------------------------------------------------------------------
jobs: dict[str, dict] = {}
jobs_lock = threading.Lock()
executor  = ThreadPoolExecutor(max_workers=MAX_WORKERS)

# ---------------------------------------------------------------------------
# Signing key
# ---------------------------------------------------------------------------
_key_lock = threading.Lock()


def ensure_signing_key():
    """Generate a melange RSA keypair on first use if one doesn't exist."""
    with _key_lock:
        if os.path.exists(SIGNING_KEY):
            return
        os.makedirs(KEYS_DIR, exist_ok=True)
        subprocess.run(
            ["melange", "keygen", SIGNING_KEY],
            check=True, capture_output=True, text=True,
        )
        print(f"[melange] Generated signing key at {SIGNING_KEY}")


# ---------------------------------------------------------------------------
# Build worker
# ---------------------------------------------------------------------------
def run_build(job_id: str, yaml_path: str, archs: list[str]):
    with jobs_lock:
        jobs[job_id]["status"] = "running"

    work_dir  = os.path.dirname(yaml_path)
    yaml_name = os.path.basename(yaml_path)

    try:
        ensure_signing_key()
        os.makedirs(PACKAGES_DIR, exist_ok=True)

        cmd = [
            "melange", "build", yaml_name,
            "--signing-key",        SIGNING_KEY,
            "--out-dir",            PACKAGES_DIR,
            "--arch",               ",".join(archs),
            "--repository-append",  WOLFI_REPO,
            "--keyring-append",     WOLFI_KEYRING,
        ]

        if os.path.isdir(PIPELINES_DIR):
            cmd += ["--pipeline-dirs", PIPELINES_DIR]

        result = subprocess.run(cmd, capture_output=True, text=True, cwd=work_dir)

        if result.returncode != 0:
            with jobs_lock:
                jobs[job_id]["status"] = "failed"
                jobs[job_id]["output"] = result.stderr or result.stdout
                jobs[job_id]["log"]    = result.stderr + result.stdout
            print(f"[{job_id}] Build failed:\n{result.stderr[:400]}")
            return

        with jobs_lock:
            jobs[job_id]["status"] = "success"
            jobs[job_id]["output"] = PACKAGES_DIR
            jobs[job_id]["log"]    = result.stdout

        print(f"[{job_id}] Build succeeded → {PACKAGES_DIR}")

    except Exception as e:
        with jobs_lock:
            jobs[job_id]["status"] = "failed"
            jobs[job_id]["output"] = str(e)
            jobs[job_id]["log"]    = str(e)
        print(f"[{job_id}] Build error: {e}")

    finally:
        if os.path.exists(yaml_path):
            os.remove(yaml_path)


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------

@melange_bp.route("/build", methods=["POST"])
def build():
    """
    Accept a melange YAML and enqueue a package build.

    Form fields:
        file    — the melange YAML (required)
        archs   — comma-separated target architectures (default: amd64)

    Returns 202 with a job_id immediately.
    Poll /melange/status/<job_id> for the result.
    """
    file  = request.files.get("file")
    archs = [a.strip() for a in request.form.get("archs", "amd64").split(",") if a.strip()]

    if not file:
        return jsonify({"error": "no file provided"}), 400
    if not archs:
        archs = ["amd64"]

    with tempfile.NamedTemporaryFile(delete=False, suffix=".yaml") as tmp:
        file.save(tmp.name)
        yaml_path = tmp.name

    job_id = str(uuid.uuid4())
    with jobs_lock:
        jobs[job_id] = {"status": "pending", "output": None, "log": None}

    executor.submit(run_build, job_id, yaml_path, archs)
    return jsonify({"job_id": job_id, "status": "pending"}), 202


@melange_bp.route("/status/<job_id>", methods=["GET"])
def status(job_id: str):
    """
    Poll the status of a melange build job.

    Status values:
        pending  — queued, not yet started
        running  — melange build is in progress
        success  — package built; output contains the packages directory path
        failed   — build failed; output contains the error from melange
    """
    with jobs_lock:
        job = jobs.get(job_id)
    if job is None:
        return jsonify({"error": "job not found"}), 404
    return jsonify({"job_id": job_id, **job}), 200
