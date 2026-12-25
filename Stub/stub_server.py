#!/usr/bin/env python3
"""Local stand-in for the FieldLog sync backend. Standard library only.

Endpoints
---------
GET  /health   Liveness + counters.
GET  /visits   Visits accepted so far (photo payload stripped).
POST /visits   Accept one visit as JSON: {id, shopName, outcome, note, createdAt, photoJPEGBase64?}
               -> 201 {"serverID", "receivedAt", "duplicate": false}

Flaky-network behaviour (to exercise the app's retry logic)
-----------------------------------------------------------
By default the FIRST POST for any visit id is rejected with 503 ("simulated
network blip") and the next attempt succeeds. Use --fail-first N to change
that, or --offline to reject everything.

Idempotency
-----------
Uploads are keyed by visit id. If a visit was already accepted, posting it
again returns the same receipt with "duplicate": true instead of storing it
twice, so the app can safely retry after a lost response.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import threading
import uuid
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, Optional


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class StubState:
    def __init__(self, fail_first: int, offline: bool, out_dir: Optional[Path]) -> None:
        self.lock = threading.Lock()
        self.fail_first = fail_first
        self.offline = offline
        self.out_dir = out_dir
        self.attempts: Dict[str, int] = {}
        self.received: Dict[str, Dict[str, Any]] = {}


def build_handler(state: StubState):
    class StubHandler(BaseHTTPRequestHandler):
        server_version = "FieldLogStub/1.0"

        def log_message(self, format: str, *args: Any) -> None:  # noqa: A002
            # Requests are logged explicitly below in a quieter format.
            return

        def _send_json(self, status: int, payload: Dict[str, Any]) -> None:
            body = json.dumps(payload).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def _log(self, message: str) -> None:
            stamp = datetime.now().strftime("%H:%M:%S")
            print(f"[{stamp}] {message}", flush=True)

        def do_GET(self) -> None:  # noqa: N802
            path = self.path.split("?", 1)[0]
            if path == "/health":
                with state.lock:
                    self._send_json(
                        200,
                        {
                            "status": "ok",
                            "received": len(state.received),
                            "offline": state.offline,
                            "failFirst": state.fail_first,
                        },
                    )
            elif path == "/visits":
                with state.lock:
                    self._send_json(200, {"visits": list(state.received.values())})
            else:
                self._send_json(404, {"error": "not found"})

        def do_POST(self) -> None:  # noqa: N802
            path = self.path.split("?", 1)[0]
            if path != "/visits":
                self._send_json(404, {"error": "not found"})
                return

            try:
                length = int(self.headers.get("Content-Length", "0"))
                payload = json.loads(self.rfile.read(length) or b"{}")
            except (ValueError, json.JSONDecodeError):
                self._send_json(400, {"error": "invalid JSON body"})
                return

            if not isinstance(payload, dict):
                self._send_json(400, {"error": "body must be a JSON object"})
                return

            visit_id = str(payload.get("id", "")).strip()
            shop_name = str(payload.get("shopName", "")).strip()
            if not visit_id or not shop_name:
                self._send_json(400, {"error": "id and shopName are required"})
                return

            short_id = visit_id[:8]

            with state.lock:
                # Already accepted? Return the original receipt; retries are safe.
                existing = state.received.get(visit_id)
                if existing is not None:
                    self._log(f"POST '{shop_name}' (id {short_id}) -> 200 duplicate, serverID {existing['serverID']}")
                    self._send_json(
                        200,
                        {
                            "serverID": existing["serverID"],
                            "receivedAt": existing["receivedAt"],
                            "duplicate": True,
                        },
                    )
                    return

                attempt = state.attempts.get(visit_id, 0) + 1
                state.attempts[visit_id] = attempt

                if state.offline:
                    self._log(f"POST '{shop_name}' (id {short_id}, attempt {attempt}) -> 503 stub is offline")
                    self._send_json(503, {"error": "Sync server is offline (stub --offline)"})
                    return

                if attempt <= state.fail_first:
                    self._log(
                        f"POST '{shop_name}' (id {short_id}, attempt {attempt}) -> 503 simulated network blip"
                    )
                    self._send_json(503, {"error": "Simulated network blip — retry to sync"})
                    return

                record = self._accept(visit_id, payload)
                state.received[visit_id] = record
                self._log(
                    f"POST '{shop_name}' (id {short_id}, attempt {attempt}) -> 201 stored as {record['serverID']}"
                )

            self._send_json(
                201,
                {
                    "serverID": record["serverID"],
                    "receivedAt": record["receivedAt"],
                    "duplicate": False,
                },
            )

        def _accept(self, visit_id: str, payload: Dict[str, Any]) -> Dict[str, Any]:
            record = dict(payload)
            photo_b64 = record.pop("photoJPEGBase64", None)
            record["serverID"] = "srv-" + uuid.uuid4().hex[:12]
            record["receivedAt"] = utc_now_iso()
            record["hasPhoto"] = bool(photo_b64)

            if state.out_dir is not None:
                state.out_dir.mkdir(parents=True, exist_ok=True)
                safe_id = "".join(ch for ch in visit_id if ch.isalnum() or ch in "-_")
                (state.out_dir / f"{safe_id}.json").write_text(
                    json.dumps(record, indent=2), encoding="utf-8"
                )
                if photo_b64:
                    try:
                        (state.out_dir / f"{safe_id}.jpg").write_bytes(base64.b64decode(photo_b64))
                    except Exception:  # noqa: BLE001 - a bad photo must not fail the visit
                        self._log(f"Warning: could not decode photo for id {visit_id[:8]}")
            return record

    return StubHandler


class StubServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def main() -> None:
    parser = argparse.ArgumentParser(description="FieldLog local sync stub")
    parser.add_argument(
        "--host",
        default=os.environ.get("FIELDLOG_STUB_HOST", "127.0.0.1"),
        help="interface to bind (default: 127.0.0.1)",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=int(os.environ.get("FIELDLOG_STUB_PORT", "8080")),
        help="port to listen on (default: 8080)",
    )
    parser.add_argument(
        "--fail-first",
        type=int,
        default=int(os.environ.get("FIELDLOG_FAIL_FIRST", "1")),
        metavar="N",
        help="reject the first N attempts for each visit id with 503 (default: 1)",
    )
    parser.add_argument(
        "--offline",
        action="store_true",
        help="reject every upload with 503, to simulate no signal",
    )
    parser.add_argument(
        "--out-dir",
        default=None,
        help="optional directory to save accepted visits (JSON + JPG) into",
    )
    args = parser.parse_args()

    state = StubState(
        fail_first=args.fail_first,
        offline=args.offline,
        out_dir=Path(args.out_dir) if args.out_dir else None,
    )

    try:
        server = StubServer((args.host, args.port), build_handler(state))
    except OSError as error:
        print(
            f"[stub] Could not listen on {args.host}:{args.port} ({error}). "
            "Is another process using the port? Try FIELDLOG_STUB_PORT=9090 ./run.sh",
            flush=True,
        )
        raise SystemExit(1)

    mode = "offline (all uploads fail)" if args.offline else f"fail first {args.fail_first} attempt(s) per visit"
    print(f"[stub] FieldLog sync stub listening on http://{args.host}:{args.port} — {mode}", flush=True)
    if args.out_dir:
        print(f"[stub] Accepted visits are saved to {args.out_dir}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        print("[stub] Stopped", flush=True)


if __name__ == "__main__":
    main()
