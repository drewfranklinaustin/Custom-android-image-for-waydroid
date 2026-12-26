#!/usr/bin/env python3
import asyncio
import asyncssh
import sys

EXTERNAL_BIND_IP = "0.0.0.0"
EXTERNAL_PORT = 2222
ALLOWED_TARGET_IP = "10.200.0.2"
ALLOWED_TARGET_PORTS = {22, 6000}
AUTHORIZED_KEYS_PATH = "/etc/ssh/airgap_authorized_keys"
HOST_KEY_PATH = "/etc/ssh/airgap_bastion_key"

class AirGapBastionServer(asyncssh.SSHServer):
    def connection_made(self, conn):
        self._peer = conn.get_extra_info("peername")[0]
        print(f"[BASTION] Incoming connection from {self._peer}")

    def begin_auth(self, username):
        # Require public-key authentication (disable password auth completely)
        return True

    def public_key_auth_supported(self):
        return True

    def validate_public_key(self, username, key):
        authorized = asyncssh.read_authorized_keys(AUTHORIZED_KEYS_PATH)
        return any(key == entry.key for entry in authorized)

    def connection_requested(self, dest_host, dest_port, orig_host, orig_port):
        # Strictly allow TCP forwarding ONLY to Android's air-gapped IP and ports 22 / 6000
        if dest_host == ALLOWED_TARGET_IP and dest_port in ALLOWED_TARGET_PORTS:
            print(f"[BASTION] Approved jump from {self._peer} -> {dest_host}:{dest_port}")
            return True
        print(f"[BASTION] BLOCKED unauthorized forward to {dest_host}:{dest_port}")
        return False

async def start_bastion():
    await asyncssh.create_server(
        AirGapBastionServer,
        EXTERNAL_BIND_IP,
        EXTERNAL_PORT,
        server_host_keys=[HOST_KEY_PATH],
        allow_pty=False,  # Prevent interactive shell on the bastion itself
    )
    print(f"[BASTION] Listening on {EXTERNAL_BIND_IP}:{EXTERNAL_PORT} -> {ALLOWED_TARGET_IP}")
    await asyncio.Future()

if __name__ == "__main__":
    try:
        asyncio.run(start_bastion())
    except (OSError, asyncssh.Error) as exc:
        sys.exit(f"Bastion failed: {exc}")
