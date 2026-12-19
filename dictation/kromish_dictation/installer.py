"""Stdlib-only downloader/installer for native Tier 0 dictation runtimes and models."""

from __future__ import annotations

import hashlib
import os
import platform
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
# Checksums are the ones GitHub and Hugging Face publish for these files.
PARAKEET_MODEL_SHA256 = "a2bc508667e1016024d4a335627c1f3d866a0b9e70a2279fed299b18e756e3d1"
SHERPA_RUNTIME_BASE = "https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.4/"
SHERPA_RUNTIMES = {  # by platform.machine(), checksums published by GitHub
    "x86_64": (
        "sherpa-onnx-v2.0.4-linux-x64-shared-no-tts.tar.bz2",
        "cfcec5d93bf52bd3d4653fe766a6cf6018ca2986563a4245617b9353c1eb1327",
    ),
    "aarch64": (
        "sherpa-onnx-v2.0.4-linux-aarch64-shared-cpu.tar.bz2",
        "e17a7c8a8871863f7d6ea5521d33b1ac9700dbf5ee131772834fbe17a1eced4e",
    ),
    "riscv64": (
        "sherpa-onnx-v2.0.4-linux-riscv64-shared.tar.bz2",
        "f1a739be7f842faedb840bde71ea74c9b6aa66cccaa1dd9389d07326bf405dae",
    ),
}
NEMOTRON_DIR_NAME = "sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-560ms-int8-2026-06-11"
NEMOTRON_URL = (
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"
    "sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-560ms-int8-2026-06-11.tar.bz2"
)
NEMOTRON_SHA256 = "c6bf5e0df765f9d5b43bc9e0536d4b4b3e7d40bdf5ecf13e45f134c51c05ae3a"
WHISPER_MODEL_SHA256 = "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"
# No checksum is published for this one: its size at least tells a download cut short.
ZIPFORMER_FR_SIZE = 398444115
WHISPER_MODEL_FILENAME = "ggml-large-v3-turbo-q5_0.bin"
WHISPER_MODEL_URL = (
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/"
    "ggml-large-v3-turbo-q5_0.bin"
)
# The corrector of sentences: llama.cpp built for Vulkan (NVIDIA, AMD and Intel cards, or the
# processor alone), from the build of its stable release v1.2.0, and a small model trained for French.
LLAMA_RUNTIME = {  # by platform.machine(), checksums published by GitHub
    "x86_64": (
        "https://github.com/ggml-org/llama.cpp/releases/download/b13368/llama-b13368-bin-ubuntu-vulkan-x64.tar.gz",
        "cf3808175fe69d93f2b5283a9585638603cb61a7b4e6bb7e03fc2f8994ebddd5",
    ),
}
# Luth-2 2B (Qwen3.5 2B trained for French, Apache 2.0). On misheard sentences, against Luth-2 0.8B
# and Qwen3.5 0.8B, it was the only one never to make a sentence worse (0.8B models changed a
# tense, or answered a question); see DEVLOG.
CORRECTOR_MODEL_FILE = "Luth-2-2B-Q4_K_M.gguf"
CORRECTOR_MODEL_URL = "https://huggingface.co/kurakurai/Luth-2-2B-GGUF/resolve/main/Luth-2-2B-Q4_K_M.gguf"
CORRECTOR_MODEL_SHA256 = "c2209df72b47fe4c5de4e56eeda892814b1fe31aa4de6b5f8a17b3590b0b627d"
CORRECTOR_VRAM_MB = 1600  # the model, its context and the buffers of llama.cpp
ZIPFORMER_FR_DIR_NAME ="sherpa-onnx-streaming-zipformer-fr-2023-04-14"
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
            if hasattr(tarfile, "data_filter"):
                tf.extract(member, dest_real, filter="data")
            else:
                tf.extract(member, dest_real)


def _download_file(
    url: str,
    dest_path: str,
    label: str,
    progress_cb: ProgressCallback,
    pct_start: int,
    pct_end: int,
    sha256: str = "",
    size: int = 0,
) -> None:
    os.makedirs(os.path.dirname(dest_path) or ".", exist_ok=True)
    tmp_path = dest_path + ".part"
    req = urllib.request.Request(url, headers={"User-Agent": "kromish-dictation/0.1"})
    digest = hashlib.sha256()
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
                    digest.update(chunk)
                    downloaded += len(chunk)
                    if total > 0:
                        frac = min(1.0, downloaded / total)
                        pct = pct_start + int(frac * (pct_end - pct_start))
                        if pct != last_pct:
                            last_pct = pct
                            mb_done = downloaded / (1024 * 1024)
                            mb_tot = total / (1024 * 1024)
                            progress_cb(pct, f"{label} ({mb_done:.0f} / {mb_tot:.0f} MB)")
        # What runs or is loaded here must be what was published: a download cut short, or
        # altered on the way, is thrown away.
        if size and downloaded != size:
            raise OSError(f"{downloaded} bytes received, {size} expected")
        if sha256 and digest.hexdigest() != sha256:
            raise OSError("checksum mismatch: the file is not the one that was published")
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

    has_bin = _ensure_sherpa_runtime("sherpa-onnx-offline-websocket-server", progress_cb)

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
                sha256=PARAKEET_MODEL_SHA256,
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


def sherpa_runtime() -> tuple[str, str] | None:
    """The (URL, checksum) of the sherpa-onnx build for this machine, or None when there is none."""
    build = SHERPA_RUNTIMES.get(platform.machine())
    if build is None:
        return None
    return SHERPA_RUNTIME_BASE + build[0], build[1]


def _ensure_sherpa_runtime(binary: str, progress_cb: ProgressCallback) -> bool:
    """Download the sherpa-onnx programs unless ``binary`` is there. Returns whether it already was."""
    bdir = local_bin_dir()
    os.makedirs(bdir, exist_ok=True)
    if shutil.which(binary) or os.path.exists(os.path.join(bdir, binary)):
        return True
    runtime = sherpa_runtime()
    if runtime is None:
        raise RuntimeError(
            f"No sherpa-onnx build is published for this kind of machine ({platform.machine()}): "
            f"install {binary} yourself, in the PATH"
        )
    url, sha256 = runtime
    rt_archive = os.path.join(base_data_dir(), "sherpa-onnx-runtime.tar.bz2")
    extract_tmp = os.path.join(base_data_dir(), ".sherpa-tmp")
    try:
        progress_cb(2, "Downloading sherpa-onnx runtime…")
        _download_file(url, rt_archive, "Downloading sherpa-onnx runtime", progress_cb, 2, 25, sha256=sha256)
        progress_cb(26, "Extracting sherpa-onnx runtime…")
        shutil.rmtree(extract_tmp, ignore_errors=True)
        _safe_extract_tar(rt_archive, extract_tmp)
        _copy_runtime(extract_tmp, bdir, os.path.join(base_data_dir(), "lib"))
    finally:
        shutil.rmtree(extract_tmp, ignore_errors=True)
        try:
            if os.path.exists(rt_archive):
                os.unlink(rt_archive)
        except OSError:
            pass
    return False


def _copy_runtime(extracted: str, bin_dir: str, lib_dir: str) -> None:
    """Copy what the archive holds in its bin/ and lib/ folders, links included."""
    os.makedirs(lib_dir, exist_ok=True)
    for root, _, files in os.walk(extracted):
        base = os.path.basename(root)
        for fname in files:
            src = os.path.join(root, fname)
            if base == "bin":
                dst = os.path.join(bin_dir, fname)
                shutil.copy2(src, dst)
                os.chmod(dst, 0o755)
            elif base == "lib":
                dst = os.path.join(lib_dir, fname)
                if os.path.islink(src):
                    if os.path.lexists(dst):
                        os.unlink(dst)
                    os.symlink(os.readlink(src), dst)
                else:
                    shutil.copy2(src, dst)


def install_whisper_model(progress_cb: ProgressCallback) -> None:
    """Download ggml-large-v3-turbo-q5_0.bin for whisper.cpp."""
    mdir = models_dir()
    os.makedirs(mdir, exist_ok=True)
    dest = os.path.join(mdir, WHISPER_MODEL_FILENAME)
    if not os.path.exists(dest):
        progress_cb(2, "Downloading Whisper Large v3 Turbo (Q5)…")
        _download_file(
            WHISPER_MODEL_URL, dest, "Downloading Whisper model", progress_cb, 2, 98, sha256=WHISPER_MODEL_SHA256
        )
    progress_cb(100, "Installed")


def install_nemotron(progress_cb: ProgressCallback) -> None:
    """Download sherpa-onnx v2.0.4 (if missing) and Nemotron-3.5 ASR Streaming 0.6B INT8 (FR/EN/auto)."""
    mdir = models_dir()
    os.makedirs(mdir, exist_ok=True)
    _ensure_sherpa_runtime("sherpa-onnx-online-websocket-server", progress_cb)
    target_dir = os.path.join(mdir, NEMOTRON_DIR_NAME)
    required = ("encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt")
    if not all(os.path.exists(os.path.join(target_dir, f)) for f in required):
        archive = os.path.join(mdir, f"{NEMOTRON_DIR_NAME}.tar.bz2")
        try:
            progress_cb(5, "Downloading Nemotron 3.5 Streaming model…")
            _download_file(
                NEMOTRON_URL, archive, "Downloading Nemotron 3.5 Streaming", progress_cb, 30, 90, sha256=NEMOTRON_SHA256
            )
            progress_cb(92, "Extracting Nemotron 3.5 Streaming model…")
            _safe_extract_tar(archive, mdir, progress_cb=progress_cb, pct_start=92, pct_end=99)
        finally:
            try:
                if os.path.exists(archive):
                    os.unlink(archive)
            except OSError:
                pass
    progress_cb(100, "Installed")


def install_zipformer_fr(progress_cb: ProgressCallback) -> None:
    """Download the sherpa-onnx programs (if missing) and the streaming French Zipformer model."""
    mdir = models_dir()
    os.makedirs(mdir, exist_ok=True)
    _ensure_sherpa_runtime("sherpa-onnx-online-websocket-server", progress_cb)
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
            _download_file(
                ZIPFORMER_FR_URL, archive, "Downloading Zipformer FR streaming", progress_cb, 30, 90, size=ZIPFORMER_FR_SIZE
            )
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


def write_kyutai_config() -> str:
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


def llama_dir() -> str:
    return os.path.join(base_data_dir(), "llama")


def corrector_paths() -> tuple[str, str, int]:
    """(llama-server, model, video memory needed in MiB) for SentenceCorrector."""
    from .corrector import find_server  # corrector does not need the installer, nor the reverse

    return find_server(base_data_dir()), os.path.join(models_dir(), CORRECTOR_MODEL_FILE), CORRECTOR_VRAM_MB


def install_corrector(progress_cb: ProgressCallback) -> None:
    """Download llama-server (Vulkan build) unless there is one, then the model."""
    server, model, _ = corrector_paths()
    if not os.access(server, os.X_OK):
        build = LLAMA_RUNTIME.get(platform.machine())
        if build is None:
            raise RuntimeError(
                f"No llama.cpp build is published for this kind of machine ({platform.machine()}): "
                "install llama-server yourself, in the PATH"
            )
        archive = os.path.join(base_data_dir(), "llama-runtime.tar.gz")
        extract_tmp = os.path.join(base_data_dir(), ".llama-tmp")
        try:
            _download_file(build[0], archive, "Downloading llama.cpp", progress_cb, 1, 8, sha256=build[1])
            shutil.rmtree(extract_tmp, ignore_errors=True)
            _safe_extract_tar(archive, extract_tmp)
            # The archive holds one folder: llama-server, the other programs and their libraries
            (top,) = os.listdir(extract_tmp)
            shutil.rmtree(llama_dir(), ignore_errors=True)
            shutil.move(os.path.join(extract_tmp, top), llama_dir())
        finally:
            shutil.rmtree(extract_tmp, ignore_errors=True)
            if os.path.exists(archive):
                os.unlink(archive)
    if not os.path.isfile(model):
        _download_file(
            CORRECTOR_MODEL_URL, model, "Downloading the corrector", progress_cb, 10, 99, sha256=CORRECTOR_MODEL_SHA256
        )
    progress_cb(100, "Installed")


def install_engine_by_id(engine_id: str, progress_cb: ProgressCallback) -> None:
    if engine_id == "corrector":
        install_corrector(progress_cb)
        return
    if engine_id == "nemotron-3.5-asr-streaming-0.6b":
        install_nemotron(progress_cb)
        return
    if engine_id == "zipformer-fr-streaming":
        install_zipformer_fr(progress_cb)
        return
    if engine_id == "kyutai-stt-1b-en-fr":
        install_kyutai_stt(progress_cb)
        return
    raise RuntimeError(f"Automatic installation is not supported for '{engine_id}'")
