"""Hidden launcher for Tomoe AI control (:22271) and chat gateway (:22300).

Reads Tomoe AI directory in priority order:
  1. --ai-home CLI flag
  2. TOMOE_AI_HOME environment variable
  3. tomoe_ai_dir saved in tomoe-bot-state.json
  4. ../engine or ../tomoe-ai sibling directories
  5. F:/tomoe-ai fallback

OS file lock prevents duplicate loads; never starts game tasks automatically.
"""
from pathlib import Path
import argparse
import contextlib
import datetime
import json
import os
import runpy
import socket
import subprocess
import sys
import traceback
import urllib.parse
import urllib.request

ROOT = Path(os.environ.get('TOMOE_BOT_HOME') or Path(__file__).resolve().parent)


def _read_saved_state() -> dict:
    state_file = ROOT / 'tomoe-bot-state.json'
    if not state_file.is_file():
        return {}
    try:
        data = json.loads(state_file.read_text(encoding='utf-8'))
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def _resolve_script(path: Path) -> Path:
    if path.is_file():
        return path
    pyc = path.with_suffix('.pyc')
    return pyc if pyc.is_file() else path


def _resolve_ai_home(cli_ai_home: str | None = None) -> Path:
    if cli_ai_home and cli_ai_home.strip():
        return Path(cli_ai_home.strip().strip('"'))
    env_ai = (os.environ.get('TOMOE_AI_HOME') or '').strip()
    if env_ai:
        return Path(env_ai.strip('"'))
    saved = _read_saved_state()
    saved_dir = str(saved.get('tomoe_ai_dir') or '').strip().strip('"')
    if saved_dir and Path(saved_dir).is_dir():
        return Path(saved_dir)
    unified_engine = ROOT.parent / 'engine'
    if (
        (unified_engine / 'data' / 'installed_version.json').is_file()
        or (unified_engine / 'run_server.py').is_file()
        or (unified_engine / 'run_server.pyc').is_file()
    ):
        return unified_engine
    sibling = ROOT.parent / 'tomoe-ai'
    if (sibling / 'run_server.py').is_file() or (sibling / 'run_server.pyc').is_file():
        return sibling
    return Path('F:/tomoe-ai')


def _resolve_control_port(cli_port: int | None = None) -> int:
    if cli_port and 1 <= cli_port <= 65535:
        return cli_port
    env_port = (os.environ.get('TOMOE_PORT') or '').strip()
    if env_port.isdigit() and 1 <= int(env_port) <= 65535:
        return int(env_port)
    saved = _read_saved_state()
    ctrl_base = str(saved.get('control_base') or '').strip()
    if ctrl_base:
        try:
            parsed = urllib.parse.urlparse(ctrl_base)
            if parsed.hostname in ('127.0.0.1', 'localhost') and parsed.port:
                return int(parsed.port)
        except Exception:
            pass
    return 22271


def healthy() -> bool:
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


def control_healthy(port: int) -> bool:
    try:
        with urllib.request.urlopen(f'http://127.0.0.1:{port}/tomoe-ai/health', timeout=2) as response:
            data = json.load(response)
        return str(data.get('status') or '').lower() == 'ok'
    except Exception:
        return False


def main():
    import msvcrt

    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument('--control', action='store_true')
    parser.add_argument('--chat-only', action='store_true')
    parser.add_argument('--ai-home', default=None)
    parser.add_argument('--port', type=int, default=None)
    args, _ = parser.parse_known_args(sys.argv[1:])

    ai_home = _resolve_ai_home(args.ai_home)
    control_port = _resolve_control_port(args.port)
    control = bool(args.control)
    server = _resolve_script(ai_home / 'run_server.py') if control else _resolve_script(ai_home / 'webui' / 'chat_server.py')
    port = control_port if control else 22300
    name = 'control-start' if control else 'model-start'
    ROOT.mkdir(parents=True, exist_ok=True)

    if not control and not args.chat_only and not control_healthy(control_port):
        # Ensure Tomoe AI control service exists for task commands; chat gateway uses :22300.
        py_ctrl = next(
            (p for p in (
                ai_home / 'runtime' / 'python' / 'pythonw.exe',
                ai_home / 'runtime' / 'python' / 'python.exe',
                ai_home / '.stackvenv-313' / 'Scripts' / 'pythonw.exe',
                ai_home / '.stackvenv-313' / 'Scripts' / 'python.exe',
                Path(sys.executable),
            ) if p.is_file()),
            Path(sys.executable),
        )
        child_env = dict(os.environ)
        child_env['TOMOE_AI_HOME'] = str(ai_home)
        child_env['TOMOE_PORT'] = str(control_port)
        child_env['TOMOE_BOT_HOME'] = str(ROOT)
        subprocess.Popen(
            [
                str(py_ctrl), '-E', '-s',
                str(Path(__file__).resolve()),
                '--control',
                '--ai-home', str(ai_home),
                '--port', str(control_port),
            ],
            cwd=str(ai_home),
            env=child_env,
            creationflags=subprocess.CREATE_NO_WINDOW,
        )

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
            if control and control_healthy(control_port):
                return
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
                    now = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=8))).isoformat()
                    if control:
                        print(f'{now} 开始启动 Tomoe AI 控制服务 (:{control_port}) | AI_HOME={ai_home}', flush=True)
                    else:
                        print(f'{now} 开始启动对话服务 (:{port} chat_server) | AI_HOME={ai_home}', flush=True)
                    if not server.is_file():
                        raise FileNotFoundError(f'找不到服务入口文件: {server}')
                    try:
                        os.environ['TOMOE_AI_HOME'] = str(ai_home)
                        os.environ['TOMOE_PORT'] = str(control_port)
                        os.chdir(str(ai_home))
                        sys.path.insert(0, str(ai_home))
                        sys.path.insert(0, str(server.parent))
                        if control:
                            sys.argv = [str(server), '--host', '127.0.0.1', '--port', str(control_port)]
                        else:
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
