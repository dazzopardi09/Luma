"""Exercise Remote v2 messages without an actual TV, network, or credentials."""
import hashlib
import io
from pathlib import Path
import ssl
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from Scripts import pair_shield as remote


class Fixture:
    def __init__(self, cert, proof):
        self.cert = cert
        self.proof = proof
        self.step = 0

    def getpeercert(self, binary_form):
        assert binary_form
        return self.cert

    def sendall(self, data):
        # Protocol v2 header and independent wire examples, including empty ACKs.
        envelope = "080210c801"
        expected, response = [
            ("52140a0961747672656d6f746512074c756d61205456", "5a00"),
            ("a201080a04080310061801", "a201081204080310061802"),
            ("f201080a04080310061001", "fa0100"),
            ("c202220a20" + self.proof.hex(), "ca02220a20" + self.proof.hex()),
        ][self.step]
        assert data[0] == len(data) - 1 and data[1:] == bytes.fromhex(envelope + expected)
        self.step += 1
        reply = bytes.fromhex(envelope + response)
        self.reply = io.BytesIO(bytes([len(reply)]) + reply)

    def recv(self, count):
        return self.reply.read(min(2, count))


for bad in ("127.0.0.1", "192.168.10.256", "example.invalid", "169.254.1.1", "172.32.0.1"):
    try:
        remote.private_host(bad)
        raise AssertionError("unsafe address accepted")
    except ValueError:
        pass

with tempfile.TemporaryDirectory() as folder, tempfile.TemporaryDirectory() as other:
    cert, _, archive, password = remote.identity(Path(folder))
    second, *_ = remote.identity(Path(other))
    peer = ssl.PEM_cert_to_DER_cert(Path(second).read_text())
    client = ssl.PEM_cert_to_DER_cert(Path(cert).read_text())
    proof = hashlib.sha256(remote.public_numbers(client) + remote.public_numbers(peer) + b"\x10\x20").digest()
    code = (proof[:1] + b"\x10\x20").hex()
    wrong = Fixture(peer, proof)
    try:
        remote.pair(wrong, cert, lambda _: ("%02x" % (proof[0] ^ 1)) + code[2:])
        raise AssertionError("wrong code accepted")
    except ValueError:
        assert wrong.step == 3
    fake = Fixture(peer, proof)
    assert remote.pair(fake, cert, lambda _: code) == peer and fake.step == 4
    data = remote.delivery("10.1.1.2", peer, archive, password)
    subprocess.run([".build/tests/handoff-tests","--pairing"], input=data, check=True)
    print("PASS remote pairing messages, fragmented replies, code confirmation and private addresses")
