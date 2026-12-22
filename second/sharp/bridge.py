"""Local emulator display + input. Never forward user input to an arbitrary AVD."""
import os
import sys
from pathlib import Path
import threading

ROOT = Path(__file__).resolve().parent
sys.path[:0] = [str(ROOT / "packages"), str(ROOT)]
import grpc
import emulator_controller_pb2 as pb
import emulator_controller_pb2_grpc as api

class Screen:
    def __init__(self, pid, name, serial):
        if (name, serial) != ("WF2Mac", 5576):
            raise ValueError("unexpected emulator")
        ini = ROOT.parent / "home/Library/Caches/TemporaryItems/avd/running" / f"pid_{int(pid)}.ini"
        os.kill(int(pid), 0)
        cfg = dict(line.split("=", 1) for line in ini.read_text().splitlines() if "=" in line)
        port = serial + 13000
        if (cfg.get("port.serial"), cfg.get("avd.name"), cfg.get("grpc.port")) != (str(serial), name, str(port)):
            raise ValueError("emulator identity mismatch")
        self.auth = (("authorization", "Bearer " + cfg["grpc.token"]),)
        self.channel = grpc.insecure_channel("127.0.0.1:" + str(port), options=(("grpc.enable_http_proxy",0),))
        self.client = api.EmulatorControllerStub(self.channel)
        self.fmt = pb.ImageFormat(format=pb.ImageFormat.RGBA8888)

    def send(self, line):
        op, *args = line.split()
        if op == "K":
            key, down = map(int, args)
            msg = pb.KeyboardEvent(codeType=pb.KeyboardEvent.Evdev, keyCode=key,
                eventType=pb.KeyboardEvent.keydown if down else pb.KeyboardEvent.keyup)
            self.client.sendKey(msg, metadata=self.auth, timeout=1)
        elif op == "T":
            x, y, down = map(int, args)
            msg = pb.TouchEvent(touches=[pb.Touch(x=x, y=y, identifier=0,
                pressure=512 if down else 0, expiration=pb.Touch.NEVER_EXPIRE)])
            self.client.sendTouch(msg, metadata=self.auth, timeout=1)

    def stream(self):
        return self.client.streamScreenshot(self.fmt, metadata=self.auth)

    def still(self):
        return self.client.getScreenshot(self.fmt, metadata=self.auth, timeout=4)


def main():
    pid, name, serial, width, height = sys.argv[1:]
    screen = Screen(int(pid), name, int(serial))
    w, h = int(width), int(height)
    done = threading.Event()
    def controls():
        try:
            for line in sys.stdin:
                screen.send(line)
        except grpc.RpcError as e:
            print("Input unavailable", e.code(), file=sys.stderr)
        finally:
            done.set()
            screen.channel.close()
    threading.Thread(target=controls, daemon=True).start()
    try:
        for image in screen.stream():
            if not image.image:
                continue
            if (image.format.width, image.format.height) != (w, h) or len(image.image) != w*h*4:
                raise ValueError("unexpected frame size, check emulator resolution")
            sys.stdout.buffer.write(image.image)
            sys.stdout.buffer.flush()
    except grpc.RpcError as e:
        if not done.is_set():
            print("Video unavailable", e.code(), file=sys.stderr)
            return 1
    except BrokenPipeError:
        pass
    return 0

if __name__ == "__main__":
    sys.exit(main())
