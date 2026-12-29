"""Optional, one-time Android TV Remote v2 pairing over the local network.

The six-character code authenticates this one TLS session. Transfer the new
client identity and exact peer certificate over Xcode's paired device channel.
No listener, third-party service, package install or running Mac is needed.
"""
import datetime
import getpass
import hashlib
import ipaddress
import os
from pathlib import Path
import plistlib
import re
import secrets
import socket
import ssl
import subprocess
import tempfile


def require(ok, why="Unexpected reply from Shield"):
    if not ok:
        raise ValueError(why)


def private_host(host):
    addr = ipaddress.IPv4Address(host)
    require(str(addr) == host and any(addr in ipaddress.ip_network(block)
            for block in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")),
            "Enter the Shield’s local IPv4 address.")
    return host


def openssl(*args, data=b""):
    return subprocess.run(["/usr/bin/openssl", *args], input=data, check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout


def identity(folder):
    key, cert = map(str, (folder / "local.key", folder / "local.crt"))
    openssl("req", "-newkey", "rsa:2048", "-nodes", "-x509", "-days", "3650",
            "-sha256", "-subj", "/CN=Luma TV", "-keyout", key, "-out", cert)
    # Use PKCS#12 settings accepted by Security.framework on Apple platforms.
    password = secrets.token_hex(24)
    archive = openssl("pkcs12", "-export", "-inkey", key, "-in", cert,
                      "-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES",
                      "-macalg", "sha1", "-passout", "stdin", data=(password + "\n").encode())
    return cert, key, archive, password


def public_numbers(der):
    pub = openssl("x509", "-inform", "DER", "-pubkey", "-noout", data=der)
    text = openssl("rsa", "-pubin", "-text", "-noout", data=pub).decode()
    m = re.search(r"Modulus:\s*([a-fA-F0-9:\s]+)\s*Exponent:\s*(\d+)", text)
    require(m, "This Shield did not supply an RSA certificate.")
    modulus = int(re.sub(r"[:\s]", "", m[1]), 16)
    exponent = int(m[2])
    return b"".join(n.to_bytes((n.bit_length() + 7) // 8, "big") for n in (modulus, exponent))


def number(n):
    return bytes([n]) if n < 128 else bytes([128 | (n & 127)]) + number(n >> 7)


def field(key, value):
    if isinstance(value, int):
        return number(key * 8) + number(value)
    return number(key * 8 + 2) + number(len(value)) + value


def integer(read):
    n = 0
    for shift in range(0, 35, 7):
        b = read(1)
        require(b)
        n |= (b[0] & 127) << shift
        if b[0] < 128:
            return n
    raise ValueError("Invalid pairing message")


def exchange(stream, kind, payload, expected):
    import io
    frame = field(1, 2) + field(2, 200) + field(kind, payload)
    stream.sendall(number(len(frame)) + frame)
    size = integer(stream.recv)
    require(0 < size <= 8192)
    received = bytearray()
    while len(received) < size:
        chunk = stream.recv(size - len(received))
        require(chunk)
        received.extend(chunk)
    buf = io.BytesIO(received)
    result = {}
    while buf.tell() < size:
        tag = integer(buf.read)
        require(tag % 8 in (0, 2) and tag // 8 not in result)
        if tag % 8 == 0:
            value = integer(buf.read)
        else:
            length = integer(buf.read)
            require(length <= size - buf.tell())
            value = buf.read(length)
        result[tag // 8] = value
    require(result.get(1) == 2 and result.get(2) == 200 and isinstance(result.get(expected), bytes),
            "The Shield did not accept pairing. Check the code and try again.")


def pair(stream, cert, ask):
    peer = stream.getpeercert(binary_form=True)
    require(peer)
    exchange(stream, 10, field(1, b"atvremote") + field(2, b"Luma TV"), 11)
    encoding = field(1, 3) + field(2, 6)
    exchange(stream, 20, field(1, encoding) + field(3, 1), 20)
    exchange(stream, 30, field(1, encoding) + field(2, 1), 31)
    code = ask("Enter the six characters shown on the Shield (hidden): ").strip()
    require(re.fullmatch("[0-9A-Fa-f]{6}", code), "Expected six hexadecimal characters.")
    values = public_numbers(ssl.PEM_cert_to_DER_cert(Path(cert).read_text())) + public_numbers(peer)
    proof = hashlib.sha256(values + bytes.fromhex(code[2:])).digest()
    require(proof[0] == int(code[:2], 16), "Pairing code does not match this Shield.")
    exchange(stream, 40, field(1, proof), 41)
    return peer


def delivery(host, peer, archive, password):
    credential = plistlib.dumps(dict(archive=archive, passphrase=password, peer=peer), fmt=plistlib.FMT_BINARY)
    return plistlib.dumps(dict(address=private_host(host), credential=credential, created=datetime.datetime.utcnow()),
                          fmt=plistlib.FMT_BINARY)


def main():
    os.umask(0o077)
    host = private_host(input("Shield IP shown in Luma: ").strip())
    device = input("Apple TV name as shown in Xcode: ").strip()
    require(device and not device.startswith("-"), "Enter the Apple TV name.")
    app = input("App ID shown in Luma: ").strip()
    require(re.fullmatch(r"app\.lumaplayer\.tv\.t[A-Za-z0-9]{10}[A-Za-z0-9.-]{0,100}", app), "Check the Luma App ID.")
    print("Switch to the Shield input. Leave the Shield awake for the pairing code.")
    input("Press Return when you can see the Shield. ")
    with tempfile.TemporaryDirectory(dir=Path(__file__).resolve().parents[1], prefix=".luma-pair-") as name:
        folder = Path(name)
        cert, key, archive, password = identity(folder)
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        # Android TV uses a self-signed certificate. The displayed code binds
        # both public keys before we accept the certificate for future pinning.
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        ctx.load_cert_chain(cert, key)
        with socket.create_connection((host, 6467), timeout=12) as sock, ctx.wrap_socket(sock) as stream:
            peer = pair(stream, cert, getpass.getpass)
        source = folder / "LumaSetup.bin"
        source.write_bytes(delivery(host, peer, archive, password))
        input("Return to Luma on Apple TV, then press Return to transfer the pairing. ")
        subprocess.run(["/usr/bin/xcrun", "devicectl", "device", "copy", "to", "--device", device,
                        "--domain-type", "appDataContainer", "--domain-identifier", app,
                        "--source", str(source), "--destination", "Library/Caches/LumaSetup.bin",
                        "--timeout", "45", "--quiet"], check=True)
    print("In Luma choose Import pairing, then Save room. The Mac can sleep.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError, KeyboardInterrupt, EOFError) as problem:
        if isinstance(problem, ValueError):
            print(problem)
        raise SystemExit("Pairing incomplete. Check the two devices, Xcode connection and Luma setup, then retry.")
