"""Hardware detection and automatic ASR tier selection."""

from __future__ import annotations

from dataclasses import asdict, dataclass
import ctypes.util
import glob
import os
import re
import shutil
import subprocess
from typing import Any


def physical_core_count() -> int:
    """Count physical CPU cores (excluding SMT/hyperthreads), falling back to logical count."""
    cores: set[tuple[str, str]] = set()
    for cpu_dir in glob.glob("/sys/devices/system/cpu/cpu[0-9]*"):
        try:
            with open(os.path.join(cpu_dir, "topology", "physical_package_id"), "r", encoding="utf-8") as f:
                pkg = f.read().strip()
            with open(os.path.join(cpu_dir, "topology", "core_id"), "r", encoding="utf-8") as f:
                cid = f.read().strip()
            cores.add((pkg, cid))
        except OSError:
            continue
    return len(cores) if cores else (os.cpu_count() or 4)


@dataclass(frozen=True)
class GpuInfo:
    name: str = ""
    vram_mb: int = 0
    vendor: str = ""
    cuda_status: str = "none"  # "ok", "nvml_mismatch", "no_driver", "none"
    cuda_detail: str = ""
    vulkan_available: bool = False
    vulkan_device_type: str = ""  # "discrete", "integrated", ""
    vulkan_driver: str = ""


@dataclass(frozen=True)
class HardwareProfile:
    cpu_model: str
    cpu_cores: int
    ram_mb: int
    gpu: GpuInfo
    hardware_tier: int
    effective_tier: int
    tier_reason: str
    capture_backend: str
    injection_backend: str
    available_injectors: list[str]
    ydotoold_socket: str

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


# Known mobile/desktop VRAM fallbacks when lspci detects an NVIDIA GPU
# but NVML is unavailable (e.g. driver/library mismatch before reboot).
_KNOWN_VRAM_MB = (
    (r"3050\s*ti", 4096),
    (r"3050", 4096),
    (r"3060\s*laptop|3060\s*mobile", 6144),
    (r"3060", 12288),
    (r"3070\s*ti\s*laptop|3070\s*mobile", 8192),
    (r"3080\s*laptop|3080\s*mobile", 8192),
    (r"3090", 24576),
    (r"4050", 6144),
    (r"4060", 8192),
    (r"4070\s*laptop|4070\s*mobile", 8192),
    (r"4070", 12288),
    (r"4080\s*laptop|4080\s*mobile", 12288),
    (r"4080", 16384),
    (r"4090\s*laptop|4090\s*mobile", 16384),
    (r"4090", 24576),
)


def _run_cmd(args: list[str], timeout: float = 2.0) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return proc.returncode, proc.stdout.strip(), proc.stderr.strip()
    except (OSError, subprocess.TimeoutExpired) as exc:
        return -1, "", str(exc)


def _read_cpu_model() -> str:
    try:
        with open("/proc/cpuinfo", "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.lower().startswith("model name"):
                    _, _, value = line.partition(":")
                    return value.strip()
    except OSError:
        pass
    return "Unknown CPU"


def _read_ram_mb() -> int:
    try:
        with open("/proc/meminfo", "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    parts = line.split()
                    if len(parts) >= 2 and parts[1].isdigit():
                        return int(parts[1]) // 1024
    except OSError:
        pass
    return 0


def _estimate_vram_from_name(name: str) -> int:
    lower = name.lower()
    for pattern, vram in _KNOWN_VRAM_MB:
        if re.search(pattern, lower):
            return vram
    return 0


def detect_gpu() -> GpuInfo:
    """Detect NVIDIA GPU and CUDA/NVML status without raising."""
    if shutil.which("nvidia-smi"):
        rc, out, err = _run_cmd(
            [
                "nvidia-smi",
                "--query-gpu=name,memory.total,driver_version",
                "--format=csv,noheader,nounits",
            ]
        )
        combined = f"{out}\n{err}"
        if rc == 0 and out:
            line = out.splitlines()[0]
            parts = [p.strip() for p in line.split(",")]
            name = parts[0] if parts else "NVIDIA GPU"
            vram_mb = int(parts[1]) if len(parts) > 1 and parts[1].isdigit() else 0
            driver = parts[2] if len(parts) > 2 else ""
            return GpuInfo(
                name=name,
                vram_mb=vram_mb,
                vendor="nvidia",
                cuda_status="ok",
                cuda_detail=f"NVIDIA driver {driver}".strip(),
            )
        if "driver/library version mismatch" in combined.lower():
            name = _lspci_nvidia_name() or "NVIDIA GPU"
            vram_mb = _estimate_vram_from_name(name)
            m = re.search(r"NVML library version:\s*([0-9.]+)", combined)
            ver = f" ({m.group(1)})" if m else ""
            return GpuInfo(
                name=name,
                vram_mb=vram_mb,
                vendor="nvidia",
                cuda_status="nvml_mismatch",
                cuda_detail=f"NVML driver/library mismatch{ver} — reboot needed for CUDA",
            )

    nvidia_name = _lspci_nvidia_name()
    if nvidia_name:
        vk_ok, _, _, vk_type, vk_driver = detect_vulkan_gpu()
        return GpuInfo(
            name=nvidia_name,
            vram_mb=_estimate_vram_from_name(nvidia_name),
            vendor="nvidia",
            cuda_status="no_driver",
            cuda_detail="NVIDIA GPU detected, CUDA driver unavailable",
            vulkan_available=vk_ok,
            vulkan_device_type=vk_type,
            vulkan_driver=vk_driver,
        )

    vk_ok, vk_vendor, vk_name, vk_type, vk_driver = detect_vulkan_gpu()
    if vk_ok:
        return GpuInfo(
            name=vk_name,
            vram_mb=0,
            vendor=vk_vendor,
            cuda_status="none",
            cuda_detail="",
            vulkan_available=True,
            vulkan_device_type=vk_type,
            vulkan_driver=vk_driver,
        )
    return GpuInfo()


_VULKAN_VENDORS = {
    "0x8086": "intel",
    "0x1002": "amd",
    "0x10de": "nvidia",
}


def parse_vulkaninfo_summary(output: str) -> tuple[bool, str, str, str, str]:
    """Parse ``vulkaninfo --summary`` and return (available, vendor, name, device_type, driver).

    Prefers discrete GPUs over integrated GPUs and ignores CPU/software rasterizers (llvmpipe).
    """
    candidates: list[tuple[int, str, str, str, str]] = []
    in_devices = False
    current: dict[str, str] = {}

    def flush() -> None:
        if not current:
            return
        raw_type = current.get("deviceType", "")
        if "DISCRETE_GPU" in raw_type:
            rank, dev_type = 2, "discrete"
        elif "INTEGRATED_GPU" in raw_type:
            rank, dev_type = 1, "integrated"
        else:
            current.clear()
            return
        vid = current.get("vendorID", "").lower()
        vendor = _VULKAN_VENDORS.get(vid, "other")
        name = current.get("deviceName", "").strip()
        driver = current.get("driverName", "").strip()
        candidates.append((rank, vendor, name, dev_type, driver))
        current.clear()

    for line in output.splitlines():
        stripped = line.strip()
        if stripped == "Devices:":
            in_devices = True
            continue
        if not in_devices:
            continue
        if re.match(r"^GPU\d+:$", stripped):
            flush()
            continue
        m = re.match(r"^(\w+)\s*=\s*(.+)$", stripped)
        if m:
            current[m.group(1)] = m.group(2).strip()
    flush()

    if not candidates:
        return False, "", "", "", ""
    candidates.sort(key=lambda item: item[0], reverse=True)
    _, vendor, name, dev_type, driver = candidates[0]
    return True, vendor, name, dev_type, driver


def _lspci_non_nvidia_gpu() -> tuple[str, str]:
    if not shutil.which("lspci"):
        return "", ""
    rc, out, _ = _run_cmd(["lspci"])
    if rc != 0:
        return "", ""
    for line in out.splitlines():
        if not re.search(r"(vga|3d|display)", line, re.IGNORECASE):
            continue
        lower = line.lower()
        if "intel" in lower:
            _, _, rest = line.partition(": ")
            return "intel", rest.strip()
        if "amd" in lower or "ati " in lower or "radeon" in lower:
            _, _, rest = line.partition(": ")
            return "amd", rest.strip()
    return "", ""


def detect_vulkan_gpu() -> tuple[bool, str, str, str, str]:
    """Detect a hardware Vulkan GPU (Intel/AMD/NVIDIA), ignoring software renderers."""
    if shutil.which("vulkaninfo"):
        rc, out, _ = _run_cmd(["vulkaninfo", "--summary"], timeout=4.0)
        if rc == 0 and out:
            result = parse_vulkaninfo_summary(out)
            if result[0]:
                return result
    # Lightweight fallback when vulkaninfo is not installed
    has_render_node = bool(glob.glob("/dev/dri/renderD*"))
    has_libvulkan = bool(ctypes.util.find_library("vulkan"))
    if has_render_node and has_libvulkan:
        vendor, name = _lspci_non_nvidia_gpu()
        if vendor:
            return True, vendor, name, "integrated", "vulkan"
    return False, "", "", "", ""


def _lspci_nvidia_name() -> str:
    if not shutil.which("lspci"):
        return ""
    rc, out, _ = _run_cmd(["lspci"])
    if rc != 0:
        return ""
    for line in out.splitlines():
        if re.search(r"(vga|3d|display).*nvidia", line, re.IGNORECASE):
            m = re.search(r"\[([^\]]*(?:GeForce|RTX|GTX|Quadro|Tesla|A\d{2,4})[^\]]*)\]", line, re.IGNORECASE)
            if m:
                return m.group(1).strip()
            _, _, rest = line.partition(": ")
            return rest.strip()
    return ""


def tier_for_vram_mb(vram_mb: int) -> int:
    """Return tier 0-3 for the given VRAM capacity in MiB."""
    if vram_mb >= 12 * 1024:
        return 3
    if vram_mb >= 6 * 1024:
        return 2
    if vram_mb >= 2 * 1024:
        return 1
    return 0


def select_tiers(gpu: GpuInfo) -> tuple[int, int, str]:
    """Return (hardware_tier, effective_tier, reason)."""
    hw_tier = tier_for_vram_mb(gpu.vram_mb) if gpu.vendor == "nvidia" else 0
    if gpu.vendor == "nvidia" and gpu.cuda_status == "ok":
        return (
            hw_tier,
            hw_tier,
            f"Tier {hw_tier} selected from {gpu.name} ({gpu.vram_mb} MiB VRAM, CUDA ready)",
        )
    if gpu.vendor == "nvidia" and gpu.cuda_status == "nvml_mismatch":
        return (
            hw_tier,
            0,
            f"Hardware is Tier {hw_tier} ({gpu.name}), using Tier 0 CPU fallback until reboot ({gpu.cuda_detail})",
        )
    if gpu.vendor == "nvidia" and gpu.cuda_status == "no_driver":
        return (
            hw_tier,
            0,
            f"Hardware is Tier {hw_tier} ({gpu.name}), using Tier 0 CPU fallback (CUDA unavailable)",
        )
    if gpu.vulkan_available and gpu.name:
        vk_label = f"Vulkan {gpu.vulkan_device_type} GPU detected: {gpu.name}" if gpu.vulkan_device_type else f"Vulkan GPU detected: {gpu.name}"
        return 0, 0, f"Tier 0 selected (CPU / < 2 GB VRAM; {vk_label})"
    return 0, 0, "Tier 0 selected (CPU / < 2 GB VRAM)"


def detect_capture_backend() -> str:
    if shutil.which("pw-record"):
        return "pw-record"
    if shutil.which("parecord"):
        return "parecord"
    return "none"


def find_ydotool_socket() -> str:
    candidates = []
    env_sock = os.environ.get("YDOTOOL_SOCKET")
    if env_sock:
        candidates.append(env_sock)
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR", "")
    if runtime_dir:
        candidates.append(os.path.join(runtime_dir, ".ydotool_socket"))
    candidates.extend(["/tmp/.ydotool_socket", "/run/ydotoold.socket"])
    for path in candidates:
        if os.path.exists(path):
            return path
    return ""


def _uinput_writable() -> bool:
    try:
        fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        os.close(fd)
        return True
    except OSError:
        return False


def detect_injection_backends() -> tuple[str, list[str], str]:
    session = os.environ.get("XDG_SESSION_TYPE", "").lower()
    ydotool_sock = find_ydotool_socket()
    available: list[str] = []

    has_wl_copy = bool(shutil.which("wl-copy"))
    has_uinput = _uinput_writable()
    if has_uinput and has_wl_copy:
        available.append("uinput+wl-copy")
    if shutil.which("wtype"):
        available.append("wtype")
    if shutil.which("ydotool"):
        available.append("ydotool")
    if shutil.which("xdotool"):
        available.append("xdotool")
    if has_wl_copy:
        available.append("wl-copy")

    if session == "wayland":
        if "uinput+wl-copy" in available:
            return "uinput+wl-copy", available, ydotool_sock
        if "ydotool" in available and ydotool_sock:
            return "ydotool", available, ydotool_sock
        if "wtype" in available:
            return "wtype", available, ydotool_sock
        if "wl-copy" in available:
            return "wl-copy", available, ydotool_sock
        if "xdotool" in available:
            return "xdotool", available, ydotool_sock
    else:
        if "xdotool" in available:
            return "xdotool", available, ydotool_sock
        if "ydotool" in available and ydotool_sock:
            return "ydotool", available, ydotool_sock
        if "wtype" in available:
            return "wtype", available, ydotool_sock
        if "wl-copy" in available:
            return "wl-copy", available, ydotool_sock

    return "none", available, ydotool_sock


def probe_hardware() -> HardwareProfile:
    gpu = detect_gpu()
    hw_tier, eff_tier, reason = select_tiers(gpu)
    injector, available_injectors, ydotool_sock = detect_injection_backends()
    return HardwareProfile(
        cpu_model=_read_cpu_model(),
        cpu_cores=os.cpu_count() or 1,
        ram_mb=_read_ram_mb(),
        gpu=gpu,
        hardware_tier=hw_tier,
        effective_tier=eff_tier,
        tier_reason=reason,
        capture_backend=detect_capture_backend(),
        injection_backend=injector,
        available_injectors=available_injectors,
        ydotoold_socket=ydotool_sock,
    )
