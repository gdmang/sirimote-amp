"""Learn and send IR codes with a Broadlink RM device (RM4 mini, RM mini 3, ...).

  python broadlink_ir.py setup              find the Broadlink on the network and remember it
  python broadlink_ir.py learn vol_up       press the button on the Maia remote when asked
  python broadlink_ir.py send vol_up

Device and codes are stored next to this script in broadlink.json.
"""
import base64
import json
import sys
import time
from pathlib import Path

import broadlink
from broadlink.exceptions import ReadError, StorageError

STORE = Path(__file__).with_name("broadlink.json")


def load():
    if STORE.exists():
        return json.loads(STORE.read_text())
    return {"device": None, "codes": {}}


def save(data):
    STORE.write_text(json.dumps(data, indent=2))


def connect(data):
    d = data.get("device")
    if not d:
        sys.exit("No Broadlink device saved. Run: broadlink_ir.py setup")
    dev = broadlink.gendevice(int(d["devtype"]), (d["host"], 80), bytes.fromhex(d["mac"]))
    dev.auth()
    return dev


def setup(data):
    print("Searching for Broadlink devices (5 s)...")
    devices = broadlink.discover(timeout=5)
    if not devices:
        sys.exit("None found. Make sure the Broadlink is set up in its app and on the same Wi-Fi.")
    for i, dev in enumerate(devices):
        print(f"[{i}] {dev.model or dev.type} at {dev.host[0]}")
    idx = 0 if len(devices) == 1 else int(input("Which one? "))
    dev = devices[idx]
    data["device"] = {"devtype": dev.devtype, "host": dev.host[0], "mac": dev.mac.hex()}
    save(data)
    print(f"Saved {dev.host[0]}. Tip: give it a fixed IP address in your router.")


def learn(data, name):
    dev = connect(data)
    dev.enter_learning()
    print(f"Point the Maia remote at the Broadlink and press the button for '{name}'...")
    deadline = time.time() + 30
    while time.time() < deadline:
        time.sleep(0.5)
        try:
            packet = dev.check_data()
        except (ReadError, StorageError):
            continue
        data["codes"][name] = base64.b64encode(packet).decode()
        save(data)
        print(f"Learned '{name}'.")
        return
    sys.exit("Nothing received within 30 s.")


def send(data, name):
    code = data["codes"].get(name)
    if not code:
        sys.exit(f"No code learned for '{name}'. Run: broadlink_ir.py learn {name}")
    connect(data).send_data(base64.b64decode(code))


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    data = load()
    cmd = sys.argv[1]
    if cmd == "setup":
        setup(data)
    elif cmd in ("learn", "send") and len(sys.argv) == 3:
        (learn if cmd == "learn" else send)(data, sys.argv[2])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
