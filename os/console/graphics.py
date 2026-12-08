"""Choose a working local-display renderer before starting the Qt panel.

Only the panel process receives these settings. Monitoring stays on the CPU.
Qt still rasterizes ordinary widgets on the CPU; RHI composites them with GL.
"""
import os
from pathlib import Path
import re
import signal
import subprocess
import sys

HERE = Path(__file__).resolve().parent
GRAPHICS_KEYS = ('__NV_PRIME_RENDER_OFFLOAD', '__GLX_VENDOR_LIBRARY_NAME',
                 '__NV_PRIME_RENDER_OFFLOAD_PROVIDER', 'QT_WIDGETS_RHI',
                 'QT_WIDGETS_RHI_BACKEND', 'QT_WIDGETS_HIGHDPI_DOWNSCALE', 'QT_XCB_GL_INTEGRATION',
                 'AIRLINK_PANEL_RENDERER', 'DRI_PRIME')
PCI_ROOT = Path('/sys/bus/pci/devices')


def nvidia_providers(environment):
    """Ask this X server which NVIDIA offload devices it actually exposes."""
    try:
        result = subprocess.run(['/usr/bin/xrandr', '--listproviders'],
                                env={**environment, 'LC_ALL': 'C'}, capture_output=True,
                                text=True, timeout=3, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return []
    if result.returncode:
        return []
    return list(dict.fromkeys(re.findall(r'\bname:\s*(NVIDIA-[A-Za-z0-9_-]+)\s*$',
                                        result.stdout, re.MULTILINE)))[:8]


def mesa_devices():
    """Prefer Intel fallback, using stable PCI addresses for each Mesa GPU."""
    devices = []
    for path in sorted(PCI_ROOT.glob('*')):
        if not re.fullmatch(r'[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]', path.name):
            continue
        try:
            if int((path / 'class').read_text().strip(), 16) >> 16 != 0x03:
                continue
            driver = (path / 'driver').resolve().name
            if not (path / 'driver').is_symlink() or driver not in {
                    'amdgpu', 'radeon', 'i915', 'xe', 'nouveau'}:
                continue
        except (OSError, ValueError):
            continue
        devices.append((0 if driver in {'i915', 'xe'} else 1,
                        'pci-' + path.name.replace(':', '_').replace('.', '_')))
    return [device for _, device in sorted(devices)[:8]]


def hardware_candidates(gl):
    nvidia = {**gl, '__NV_PRIME_RENDER_OFFLOAD': '1', '__GLX_VENDOR_LIBRARY_NAME': 'nvidia'}
    yield nvidia, True
    for provider in nvidia_providers(gl):
        yield {**nvidia, '__NV_PRIME_RENDER_OFFLOAD_PROVIDER': provider}, True
    for device in mesa_devices():
        yield {**gl, 'DRI_PRIME': device}, False
    yield gl, False


def raster_environment(environment):
    result = dict(environment)
    for key in GRAPHICS_KEYS:
        result.pop(key, None)
    result['QT_WIDGETS_RHI'] = '0'
    result['AIRLINK_PANEL_RENDERER'] = 'Standard rendering (CPU)'
    return result


def renderer(environment, require_nvidia=False):
    """Require a direct hardware GL renderer; never mislabel llvmpipe as GPU."""
    try:
        result = subprocess.run(['/usr/bin/glxinfo', '-B'], env={**environment, 'LC_ALL': 'C'},
                                capture_output=True, text=True, timeout=5, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if result.returncode:
        return None
    values = dict(line.strip().split(': ', 1) for line in result.stdout.splitlines()
                  if ': ' in line)
    name = values.get('OpenGL renderer string', '').strip()
    if require_nvidia and 'nvidia' not in values.get('OpenGL vendor string', '').lower():
        return None
    if (not name or values.get('direct rendering') != 'Yes'
            or values.get('Accelerated', '').lower() == 'no'
            or any(x in name.lower() for x in ('llvmpipe', 'softpipe', 'swrast', 'software'))):
        return None
    return name[:200]


def qt_works(environment):
    """Probe out-of-process so a broken driver cannot crash the panel launcher."""
    try:
        result = subprocess.run([sys.executable, str(HERE / 'graphics_probe.py')],
                                env=environment, capture_output=True, timeout=8, check=False)
        return result.returncode == 0 and b'AIRLINK_GL_FRAME_OK' in result.stdout
    except (OSError, subprocess.TimeoutExpired):
        return False


def rendering_environments(environment, stopped=lambda: False):
    """Yield working GPUs in priority order, ending with CPU rendering.

    Probe lazily so a healthy panel does not probe unused fallback devices.
    Do not relaunch a crashed renderer through a different offload alias.
    """
    base = raster_environment(environment)
    if not base.get('DISPLAY') or base.get('QT_QPA_PLATFORM', 'xcb') != 'xcb':
        yield base
        return
    gl = {**base, 'QT_WIDGETS_RHI': '1', 'QT_WIDGETS_RHI_BACKEND': 'opengl',
          'QT_XCB_GL_INTEGRATION': 'xcb_glx'}
    used = set()
    for candidate, require_nvidia in hardware_candidates(gl):
        if stopped():
            return
        name = renderer(candidate, require_nvidia=require_nvidia)
        if stopped():
            return
        if name and name not in used and qt_works(candidate):
            used.add(name)
            candidate['AIRLINK_PANEL_RENDERER'] = f'OpenGL compositing — {name}'
            yield candidate
    if not stopped():
        yield base


def select_environment(environment):
    return next(rendering_environments(environment))


def run_panel(environment):
    """After a crash try the next GPU, then CPU; never retry intentional stops."""
    child = None
    stopping = False

    def stop(signum, frame):
        nonlocal stopping
        stopping = True
        if child is not None and child.poll() is None:
            child.send_signal(signum)

    previous = {sig: signal.signal(sig, stop) for sig in (signal.SIGTERM, signal.SIGINT)}
    try:
        code = 0
        for settings in rendering_environments(environment, stopped=lambda: stopping):
            if stopping:
                return 0
            print('AirLink local graphics: ' + settings['AIRLINK_PANEL_RENDERER'], flush=True)
            child = subprocess.Popen([sys.executable, str(HERE / 'panel.py')], env=settings)
            if stopping:
                child.terminate()
            code = child.wait()
            if stopping or code == 0 or settings['QT_WIDGETS_RHI'] == '0':
                return code
            print('AirLink local graphics: renderer failed; trying the next fallback.', flush=True)
        return code
    finally:
        for sig, handler in previous.items():
            signal.signal(sig, handler)


if __name__ == '__main__':
    sys.exit(run_panel(os.environ))
