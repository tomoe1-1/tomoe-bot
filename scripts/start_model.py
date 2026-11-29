"""Hidden chat_server launcher for :22300 (Kilo free / OFM). OS lock prevents duplicate loads."""
from pathlib import Path
import contextlib
import datetime
import json
import os
import runpy
import socket
import subprocess
import sys
import traceback
import urllib.request

ROOT = Path(os.environ.get('TOMOE_BOT_HOME') or Path(__file__).resolve().parent)


def _resolve_ai_home() -> Path:
    env_ai = os.environ.get('TOMOE_AI_HOME')
    if env_ai:
        return Path(env_ai)
    unified_engine = ROOT.parent / 'engine'
    if (unified_engine / 'data' / 'installed_version.json').is_file() or (unified_engine / 'run_server.py').is_file():
        return unified_engine
    sibling = ROOT.parent / 'tomoe-ai'
    if (sibling / 'run_server.py').is_file():
        return sibling
    return Path('F:/tomoe-ai')


AI_HOME = _resolve_ai_home()
SERVER = AI_HOME / 'webui' / 'chat_server.py'
CONTROL_PORT = int(os.environ.get('TOMOE_PORT') or 22271)


def healthy():
    try:
        with urllib.request.urlopen('http://127.0.0.1:22300/health', timeout=2) as response:
            data = json.load(response)
        status = str(data.get('status') or '').lower()
        if status not in ('ok', 'degraded'):
            return False
        provider = str(data.get('provider') or '').lower()
        if provider in ('kilo', 'ofm', 'openai', 'custom'):
            return True
        model = str(data.get('model') or '')
        if model == 'Qwen3-VL-2B-Instruct':
            return True
        if model and 'base_url' in data:
            return True
        return False
    except Exception:
        return False


def main():
    import msvcrt
    control = '--control' in sys.argv[1:]
    server = (AI_HOME / 'run_server.py') if control else SERVER
    port = CONTROL_PORT if control else 22300
    name = 'control-start' if control else 'model-start'
    ROOT.mkdir(parents=True, exist_ok=True)
    if not control:
        # Ensure control exists for task commands; chat history uses :22300.
        py_ctrl = next(
            (p for p in (
                AI_HOME / 'runtime' / 'python' / 'pythonw.exe',
                AI_HOME / '.stackvenv-313' / 'Scripts' / 'pythonw.exe',
                Path(sys.executable),
            ) if p.is_file()),
            Path(sys.executable),
        )
        subprocess.Popen([
            str(py_ctrl), '-E', '-s',
            str(Path(__file__).resolve()), '--control',
        ], cwd=str(AI_HOME), creationflags=subprocess.CREATE_NO_WINDOW)
    with (ROOT / (name + '.lock')).open('a+b') as lease:
        lease.seek(0, 2)
        if lease.tell() == 0:
            lease.write(b'0')
            lease.flush()
        lease.seek(0)
        try:
            msvcrt.locking(lease.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            return  # Another launcher owns loading or serving; never replay.
        try:
            if not control and healthy():
                return
            # Refuse a foreign/starting listener instead of loading a second copy.
            with socket.socket() as check:
                if check.connect_ex(('127.0.0.1', port)) == 0:
                    if control:
                        return  # Never replace an existing control listener.
                    if healthy():
                        return
                    raise RuntimeError('22300端口已被占用，但对话健康检查未通过。请检查原服务或重启 chat_server。')
            with (ROOT / (name + '.log')).open('w', encoding='utf-8', buffering=1) as log:
                with contextlib.redirect_stdout(log), contextlib.redirect_stderr(log):
                    print(datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat(),
                          '开始启动对话服务 (Kilo/OFM chat_server)', flush=True)
                    try:
                        os.chdir(str(AI_HOME))
                        sys.path.insert(0, str(AI_HOME))
                        sys.path.insert(0, str(server.parent))
                        sys.argv = [str(server)]
                        # pythonw has no console streams; uvicorn must not call isatty on None.
                        runpy.run_path(str(server), run_name='__main__')
                    except BaseException:
                        traceback.print_exc()
                        raise
        except Exception:
            with (ROOT / (name + '.log')).open('a', encoding='utf-8') as log:
                traceback.print_exc(file=log)
        finally:
            lease.seek(0)
            msvcrt.locking(lease.fileno(), msvcrt.LK_UNLCK, 1)


if __name__ == '__main__':
    main()
