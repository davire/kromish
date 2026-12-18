"""Stdlib-only downloader/installer for native Tier 0 dictation runtimes and models."""

from __future__ import annotations

import os
import shutil
import subprocess
import tarfile
import urllib.error
import urllib.request
from typing import Callable


ProgressCallback = Callable[[int, str], None]

PARAKEET_MODEL_DIR_NAME = "sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8"
PARAKEET_MODEL_URL = (
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"
    "sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8.tar.bz2"
)
SHERPA_RUNTIME_URL = (
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.15/"
    "sherpa-onnx-v1.12.15-linux-x64-shared.tar.bz2"
)
WHISPER_MODEL_FILENAME = "ggml-large-v3-turbo-q5_0.bin"
WHISPER_MODEL_URL = (
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/"
    "ggml-large-v3-turbo-q5_0.bin"
)
ZIPFORMER_FR_DIR_NAME = "sherpa-onnx-streaming-zipformer-fr-2023-04-14"
ZIPFORMER_FR_URL = (
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"
    "sherpa-onnx-streaming-zipformer-fr-2023-04-14.tar.bz2"
)


def base_data_dir() -> str:
    xdg = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return os.path.join(xdg, "kromish", "dictation")


def local_bin_dir() -> str:
    return os.path.join(base_data_dir(), "bin")


def models_dir() -> str:
    return os.path.join(base_data_dir(), "models")


def _safe_extract_tar(
    archive_path: str,
    dest_dir: str,
    progress_cb: ProgressCallback | None = None,
    pct_start: int = 94,
    pct_end: int = 99,
) -> None:
    """Extract a tar archive safely in a single pass, blocking absolute paths and '..' traversal."""
    dest_real = os.path.realpath(dest_dir)
    os.makedirs(dest_real, exist_ok=True)
    with tarfile.open(archive_path, "r:*") as tf:
        idx = 0
        for member in tf:
            if os.path.isabs(member.name):
                raise RuntimeError(f"Refusing unsafe archive member: {member.name}")
            target_path = os.path.realpath(os.path.join(dest_real, member.name))
            if not (target_path == dest_real or target_path.startswith(dest_real + os.sep)):
                raise RuntimeError(f"Refusing unsafe archive path: {member.name}")
            if member.islnk() or member.issym():
                link_target = member.linkname
                if os.path.isabs(link_target):
                    continue
                resolved = os.path.realpath(os.path.join(os.path.dirname(target_path), link_target))
                if not (resolved == dest_real or resolved.startswith(dest_real + os.sep)):
                    continue
            idx += 1
            if progress_cb is not None and not member.isdir():
                pct = min(pct_end, pct_start + (idx % max(1, pct_end - pct_start + 1)))
                progress_cb(pct, f"Extracting {os.path.basename(member.name)}…")
            tf.extract(member, dest_real)


def _download_file(
    url: str,
    dest_path: str,
    label: str,
    progress_cb: ProgressCallback,
    pct_start: int,
    pct_end: int,
) -> None:
    os.makedirs(os.path.dirname(dest_path) or ".", exist_ok=True)
    tmp_path = dest_path + ".part"
    req = urllib.request.Request(url, headers={"User-Agent": "kromish-dictation/0.1"})
    try:
        with urllib.request.urlopen(req, timeout=60.0) as resp:
            total = int(resp.headers.get("Content-Length") or 0)
            downloaded = 0
            last_pct = -1
            with open(tmp_path, "wb") as out:
                while True:
                    chunk = resp.read(256 * 1024)
                    if not chunk:
                        break
                    out.write(chunk)
                    downloaded += len(chunk)
                    if total > 0:
                        frac = min(1.0, downloaded / total)
                        pct = pct_start + int(frac * (pct_end - pct_start))
                        if pct != last_pct:
                            last_pct = pct
                            mb_done = downloaded / (1024 * 1024)
                            mb_tot = total / (1024 * 1024)
                            progress_cb(pct, f"{label} ({mb_done:.0f} / {mb_tot:.0f} MB)")
        os.replace(tmp_path, dest_path)
    except (urllib.error.URLError, OSError) as exc:
        try:
            if os.path.exists(tmp_path):
                os.unlink(tmp_path)
        except OSError:
            pass
        raise RuntimeError(f"Download failed ({label}): {exc}") from exc


def install_parakeet(progress_cb: ProgressCallback) -> None:
    """Download native sherpa-onnx-offline binary (if missing) + Parakeet TDT 0.6B v3 INT8."""
    mdir = models_dir()
    bdir = local_bin_dir()
    os.makedirs(mdir, exist_ok=True)
    os.makedirs(bdir, exist_ok=True)

    has_bin = bool(
        shutil.which("sherpa-onnx-offline")
        or os.path.exists(os.path.join(bdir, "sherpa-onnx-offline"))
    )
    if not has_bin:
        rt_archive = os.path.join(base_data_dir(), "sherpa-onnx-runtime.tar.bz2")
        try:
            progress_cb(2, "Downloading sherpa-onnx runtime…")
            _download_file(SHERPA_RUNTIME_URL, rt_archive, "Downloading sherpa-onnx runtime", progress_cb, 2, 25)
            progress_cb(26, "Extracting sherpa-onnx runtime…")
            extract_tmp = os.path.join(base_data_dir(), ".sherpa-tmp")
            shutil.rmtree(extract_tmp, ignore_errors=True)
            _safe_extract_tar(rt_archive, extract_tmp)
            # Copy bin/ and lib/ contents into local_bin_dir/ and lib/
            lib_dir = os.path.join(base_data_dir(), "lib")
            os.makedirs(lib_dir, exist_ok=True)
            for root, _, files in os.walk(extract_tmp):
                base = os.path.basename(root)
                if base == "bin":
                    for fname in files:
                        src = os.path.join(root, fname)
                        dst = os.path.join(bdir, fname)
                        shutil.copy2(src, dst)
                        os.chmod(dst, 0o755)
                elif base == "lib":
                    for fname in files:
                        src = os.path.join(root, fname)
                        dst = os.path.join(lib_dir, fname)
                        if os.path.islink(src):
                            if os.path.lexists(dst):
                                os.unlink(dst)
                            os.symlink(os.readlink(src), dst)
                        else:
                            shutil.copy2(src, dst)
            shutil.rmtree(extract_tmp, ignore_errors=True)
        finally:
            try:
                if os.path.exists(rt_archive):
                    os.unlink(rt_archive)
            except OSError:
                pass

    target_model_dir = os.path.join(mdir, PARAKEET_MODEL_DIR_NAME)
    required = ("encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt")
    if not all(os.path.exists(os.path.join(target_model_dir, f)) for f in required):
        model_archive = os.path.join(mdir, f"{PARAKEET_MODEL_DIR_NAME}.tar.bz2")
        try:
            start_pct = 30 if not has_bin else 5
            progress_cb(start_pct, "Downloading Parakeet TDT 0.6B v3 (INT8)…")
            _download_file(
                PARAKEET_MODEL_URL,
                model_archive,
                "Downloading Parakeet model",
                progress_cb,
                start_pct,
                92,
            )
            progress_cb(94, "Extracting Parakeet model…")
            _safe_extract_tar(model_archive, mdir, progress_cb=progress_cb, pct_start=94, pct_end=99)
        finally:
            try:
                if os.path.exists(model_archive):
                    os.unlink(model_archive)
            except OSError:
                pass

    progress_cb(100, "Installed")


def install_whisper_model(progress_cb: ProgressCallback) -> None:
    """Download ggml-large-v3-turbo-q5_0.bin for whisper.cpp."""
    mdir = models_dir()
    os.makedirs(mdir, exist_ok=True)
    dest = os.path.join(mdir, WHISPER_MODEL_FILENAME)
    if not os.path.exists(dest):
        progress_cb(2, "Downloading Whisper Large v3 Turbo (Q5)…")
        _download_file(WHISPER_MODEL_URL, dest, "Downloading Whisper model", progress_cb, 2, 98)
    progress_cb(100, "Installed")


def install_zipformer_fr(progress_cb: ProgressCallback) -> None:
    """Download native sherpa-onnx streaming French Zipformer INT8 model (~80 MB)."""
    mdir = models_dir()
    os.makedirs(mdir, exist_ok=True)
    target_dir = os.path.join(mdir, ZIPFORMER_FR_DIR_NAME)
    required = (
        "encoder-epoch-29-avg-9-with-averaged-model.int8.onnx",
        "decoder-epoch-29-avg-9-with-averaged-model.int8.onnx",
        "joiner-epoch-29-avg-9-with-averaged-model.int8.onnx",
        "tokens.txt",
    )
    if not all(os.path.exists(os.path.join(target_dir, f)) for f in required):
        archive = os.path.join(mdir, f"{ZIPFORMER_FR_DIR_NAME}.tar.bz2")
        try:
            progress_cb(5, "Downloading Zipformer FR streaming model…")
            _download_file(ZIPFORMER_FR_URL, archive, "Downloading Zipformer FR streaming", progress_cb, 5, 90)
            progress_cb(92, "Extracting Zipformer FR streaming model…")
            _safe_extract_tar(archive, mdir, progress_cb=progress_cb, pct_start=92, pct_end=99)
        finally:
            try:
                if os.path.exists(archive):
                    os.unlink(archive)
            except OSError:
                pass
    progress_cb(100, "Installed")


def kyutai_config_path() -> str:
    return os.path.join(base_data_dir(), "config-stt-en_fr-hf.toml")


def write_kyutai_config(port: int = 8089) -> str:
    os.makedirs(base_data_dir(), exist_ok=True)
    path = kyutai_config_path()
    content = f"""static_dir = "{base_data_dir()}"
log_dir = "{os.path.join(base_data_dir(), 'logs')}"
instance_name = "kromish-stt"
authorized_ids = ["public_token"]

[modules.asr]
path = "/api/asr-streaming"
type = "BatchedAsr"
lm_model_file = "hf://kyutai/stt-1b-en_fr-candle/model.safetensors"
text_tokenizer_file = "hf://kyutai/stt-1b-en_fr-candle/tokenizer_en_fr_audio_8000.model"
audio_tokenizer_file = "hf://kyutai/stt-1b-en_fr-candle/mimi-pytorch-e351c8d8@125.safetensors"
asr_delay_in_tokens = 6
batch_size = 1
conditioning_learnt_padding = false
temperature = 0.0

[modules.asr.model]
audio_vocab_size = 2049
text_in_vocab_size = 8001
text_out_vocab_size = 8000
audio_codebooks = 32
output_dim = 2048

[modules.asr.model.transformer]
d_model = 2048
num_heads = 16
num_layers = 16
dim_feedforward = 8192
causal = true
norm_first = true
bias_ff = false
bias_attn = false
context = 750
max_period = 100000
use_conv_block = false
use_conv_bias = true
gating = "silu"
norm = "RmsNorm"
positional_embedding = "Rope"
conv_layout = false
conv_kernel_size = 3
kv_repeat = 1
max_seq_len = 4096

[modules.asr.model.extra_heads]
num_heads = 4
dim = 6
"""
    with open(path, "w", encoding="utf-8") as f:
        f.write(content)
    return path


def install_kyutai_stt(progress_cb: ProgressCallback) -> None:
    """Build Rust moshi-server with CUDA into ~/.local/share/kromish/dictation/bin/."""
    cargo = shutil.which("cargo")
    nvcc = shutil.which("nvcc")
    if not cargo:
        raise RuntimeError("Missing Rust toolchain (cargo). Install: sudo apt install cargo rustc")
    if not nvcc:
        pkexec = shutil.which("pkexec")
        apt_get = shutil.which("apt-get")
        if not (pkexec and apt_get):
            raise RuntimeError("Missing CUDA compiler (nvcc). Install: sudo apt install nvidia-cuda-toolkit")
        progress_cb(3, "Installing CUDA compiler (nvidia-cuda-toolkit)…")
        rc_apt = subprocess.call([pkexec, apt_get, "install", "-y", "nvidia-cuda-toolkit"])
        nvcc = shutil.which("nvcc")
        if rc_apt != 0 or not nvcc:
            raise RuntimeError("Failed to install nvidia-cuda-toolkit (cancelled or apt error)")

    progress_cb(5, "Writing Kyutai STT configuration…")
    write_kyutai_config()

    root_dir = base_data_dir()
    os.makedirs(root_dir, exist_ok=True)
    progress_cb(10, "Compiling moshi-server (Rust + CUDA)…")
    cmd = [cargo, "install", "--locked", "--features", "cuda", "--root", root_dir, "moshi-server"]
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    compiled = 0
    assert proc.stdout is not None
    tail_lines: list[str] = []
    for raw_line in proc.stdout:
        line = raw_line.strip()
        if not line:
            continue
        tail_lines.append(line)
        if len(tail_lines) > 15:
            tail_lines.pop(0)
        if line.startswith("Compiling ") or line.startswith("Downloading "):
            compiled += 1
            pct = min(96, 10 + compiled // 3)
            progress_cb(pct, line[:64])
    rc = proc.wait()
    if rc != 0:
        raise RuntimeError("cargo install moshi-server failed:\n" + "\n".join(tail_lines[-6:]))
    progress_cb(100, "Installed (weights download on first start)")


def install_engine_by_id(engine_id: str, progress_cb: ProgressCallback) -> None:
    if engine_id == "parakeet-tdt-0.6b-v3":
        install_parakeet(progress_cb)
        return
    if engine_id == "zipformer-fr-streaming":
        install_zipformer_fr(progress_cb)
        return
    if engine_id == "kyutai-stt-1b-en-fr":
        install_kyutai_stt(progress_cb)
        return
    if engine_id == "whisper-large-v3-turbo-q5":
        install_whisper_model(progress_cb)
        return
    raise RuntimeError(f"Automatic installation is not supported for '{engine_id}'")
