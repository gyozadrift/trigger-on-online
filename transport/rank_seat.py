# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""One local protocol-9 transfer. The caller owns identity and obtains the grant."""

import asyncio
import base64
import collections
import hashlib
import json
import logging
import os
from pathlib import Path
import re
import ssl
import struct
import sys
import threading

from studio_shaders import SCENE_SOURCES, prepare_lazy_scene
import view_wire

# Additional material source keys observed while drawing the pinned Cityscape A
# and two recruits. Empty GLES tables defer unused variants on a fresh device.
FIELD_SCENE_SOURCES = SCENE_SOURCES + (
    "1a168e247abbe5028ba707db9f4142ed8d79d9af", "3458f9f241fddf1f5a12de5bd59d220bf534ed43",
    "3605fa7f40b9f7ea8a03f3ff48b98d88034985c9", "3df4980489697033d59bd6a1e142b1dae2fb6110",
    "40fb2e000687ad709ac72f8decaa97fee476d2d9", "51ae58984c62c6279ebb45da002365123c01409c",
    "7e46336e6b851f41956ef27a5386f93cb4c2b524", "a2567f30315778528fe6a3c52cc4208a38ebd4d3",
    "b6d58c1b81527ca7644bec8341a1ec654a830e2a", "d37a3a78af598c70323165c4d82d58d66fb3f007",
    "d46942bedecc31d64bde7b900ffc2ef1df244955", "df14b27aa338fa5f82b0a2acfe5940c0071c7616",
    "f063709507ceed10e74b951ea4ad738cd2de3fdf",
)

from aioquic.asyncio import connect
from aioquic.asyncio.protocol import QuicConnectionProtocol
from aioquic.quic.configuration import QuicConfiguration
from aioquic.tls import Epoch
from aioquic.quic.events import (
    ConnectionTerminated, DatagramFrameReceived, HandshakeCompleted,
    StopSendingReceived, StreamDataReceived, StreamReset,
)
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey


VERSION = 9
ALPN = 'trigger-on-rank/9'
HOST = '127.0.0.1'
# A person's seat name; its place here is its fighter's seat in the field (the worker's SEATS).
SEATS = tuple(f'dev-{letter}' for letter in 'abcdefghijklmnop')
DESKS = tuple(f'desk-{letter}' for letter in 'abcd')
SEASON_FIGHTERS = tuple(f'fighter-{i+1}' for i in range(len(SEATS)))
SEASON_DESKS = tuple(f'operator-{i+1}' for i in range(len(DESKS)))
ROSTER = 16                    # Fighters in a field at most; a view lists the others in sight.
PIPE_LIMIT = 16384             # Including LF
WIRE_LIMIT = 4096              # Local ceiling, also subject to the bundled schema
FILE_LIMIT = 2 * 1024 * 1024
HEX256 = r'[0-9a-f]{64}'
SLUG = r'[a-z0-9][a-z0-9_-]{0,63}'


FIELD_CONDITIONS = frozenset(f'{weather}.{period}' for weather in ('clear', 'rainstorm', 'snow') for period in ('day', 'night'))
# Sequence, movement, aim, buttons, physical-hand held/Ctrl bits, then 4-bit
# press and Q/E cycle counters per physical hand.
# ... then the reticle point: its direction XYZ from the chest and its range in centimetres.
MOVE = view_wire.MOVE          # Version 9's move, then the newest view read (view-wire-v10.md).
MOVE_TAG = view_wire.MOVE_TAG
INPUT_FORMAT = 'move31-v1'
MATCH_TICKS = 54001  # Frozen's fifteen-minute float clock ends on advance 54001.
DATAGRAM_LIMIT = 1100  # Leave room in a minimum-size QUIC packet.
FX_PARTS = 6  # Datagrams after a view with the Trigger items it could not carry.
VIEWS_KEPT = 64  # Views kept to read later ones on (view-wire-v10.md): twice the worker's 32.
FIELD_LINE_LIMIT = 49152     # Sixteen bilingual names, squad looks and this person's saved routes.
PANEL_LINE_LIMIT = 16384
WORLD_LINE_LIMIT = 12288     # One line of the world stream: [place, part, parts, text].
WORLD_QUEUE_LIMIT = 1 << 20  # Bytes of world lines waiting for the game; beyond this the seat fails.
SAFE_INT = (1 << 53) - 1  # Exact in the shell's JSON parser as well.


class Failure(Exception):
    def __init__(self, state='unavailable'):
        super().__init__(state)
        self.state = state


class ParentClosed(Exception):
    pass


def need(condition, state='unavailable'):
    if not condition:
        raise Failure(state)


def matches(value, pattern):
    return isinstance(value, str) and re.fullmatch(pattern, value) is not None


def unique(pairs):
    obj = dict(pairs)
    need(len(obj) == len(pairs))
    return obj


def bad_number(_):
    raise Failure()


def obj_from(data):
    obj = json.loads(data.decode('utf-8'), object_pairs_hook=unique, parse_constant=bad_number)
    need(type(obj) is dict)
    return obj


def encode(obj):
    return json.dumps(obj, separators=(',', ':'), ensure_ascii=True, allow_nan=False).encode('ascii') + b'\n'


def emit(obj):
    sys.stdout.buffer.write(encode(obj))
    sys.stdout.buffer.flush()


def status(state):
    emit({'op': 'status', 'state': state})


def b64(raw):
    return base64.urlsafe_b64encode(raw).rstrip(b'=').decode('ascii')


def nonce_bytes(value):
    need(matches(value, r'[A-Za-z0-9_-]{43}'))
    raw = base64.urlsafe_b64decode(value + '=')
    need(len(raw) == 32 and b64(raw) == value)
    return raw


def bounded_file(path, state):
    try:
        with path.open('rb') as src:
            data = src.read(FILE_LIMIT + 1)
    except OSError:
        raise Failure(state) from None
    need(len(data) <= FILE_LIMIT, state)
    return data


def prepare(cmd):
    need(cmd.keys() == {'op', 'fixture', 'seat', 'map_id'} and cmd['op'] == 'prepare')
    fixture, seat, slug = cmd['fixture'], cmd['seat'], cmd['map_id']
    need(matches(fixture, r'[0-9a-f]{32}') and seat in SEATS + DESKS + SEASON_FIGHTERS + SEASON_DESKS, 'invalid_ticket')
    need(matches(slug, SLUG), 'content_mismatch')
    raw = bounded_file(Path(__file__).with_name('rank-admission-v9.json'), 'unavailable')
    catalog = obj_from(raw)
    need(type(catalog.get('version')) is int and catalog['version'] == VERSION and catalog.get('protocol') == ALPN)
    fields = catalog.get('fields')
    need(isinstance(fields, dict) and matches(fields.get(slug), HEX256), 'content_mismatch')
    install = Path(sys.executable).resolve().parents[1]  # <install>/account/TriggerOnAccount.exe
    field = bounded_file(install / 'fields' / (slug + '.json'), 'content_mismatch')
    digest = hashlib.sha256(field).hexdigest()
    need(digest == fields[slug], 'content_mismatch')
    limit = catalog.get('max_message_bytes', WIRE_LIMIT)
    need(type(limit) is int and limit > 0)
    return fixture, seat, slug, digest, hashlib.sha256(raw).hexdigest(), min(limit, WIRE_LIMIT)


def allocation(cmd, prepared, binding=None):
    fixture, seat, slug, digest, schema, _ = prepared
    need(cmd.keys() == {'op', 'admission'} and cmd['op'] == 'connect')
    g = cmd['admission']
    need(type(g) is dict, 'invalid_ticket')
    need(g.get('fixture') == fixture and g.get('seat') == seat, 'invalid_ticket')
    need(g.get('map_id', slug) == slug and g.get('content_sha256') == digest, 'content_mismatch')
    need(g.get('protocol') == ALPN and g.get('schema_sha256') == schema, 'invalid_ticket')
    need(type(g.get('version', VERSION)) is int and g.get('version', VERSION) == VERSION, 'invalid_ticket')
    terms = 'seasonal-v1' if seat in SEASON_FIGHTERS + SEASON_DESKS else 'ordinary-v1'
    need(g.get('terms_id', 'ordinary-v1') == terms, 'invalid_ticket')
    host = g.get('worker_host')
    ports = binding.ports if binding else range(1,65536)
    need(binding.runs_match(host) if binding else host == HOST)
    need(type(g.get('worker_port')) is int and g['worker_port'] in ports)
    need(matches(g.get('worker_sha256'), HEX256))
    # The ticket is signed, not sealed: payload.signature. Reading it here only refuses an answer whose
    # parts do not belong together; the worker alone checks the signature and the clock.
    ticket = g.get('ticket')
    # Any later signature or extra part the worker may add is accepted here: a new key type must not need a new download.
    need(matches(ticket, r'[A-Za-z0-9_-]{1,2913}(?:\.[A-Za-z0-9_-]{1,512}){1,2}') and len(ticket) <= 3000, 'invalid_ticket')
    payload = ticket.split('.')[0]
    try:
        claims = obj_from(base64.urlsafe_b64decode(payload + '=' * (-len(payload) % 4)))
    except (ValueError, Failure):
        raise Failure('invalid_ticket') from None
    need(type(claims.get('expires')) is int and claims['expires'] == g.get('expires_at'), 'invalid_ticket')
    need((claims.get('fixture'), claims.get('seat'), claims.get('worker')) == (fixture, seat, g['worker_sha256']),
         'invalid_ticket')
    pem = g.get('worker_ca_pem')
    need(isinstance(pem, str) and pem.isascii() and 0 < len(pem) <= 8192)
    need(re.fullmatch(r'-----BEGIN CERTIFICATE-----\r?\n[A-Za-z0-9+/=\r\n]+-----END CERTIFICATE-----\s*', pem))
    ca = x509.load_pem_x509_certificate(pem.encode('ascii'))
    if 'worker_ca_sha256' in g:
        need(g['worker_ca_sha256'] == ca.fingerprint(hashes.SHA256()).hex())
    return g


def rejection(code):
    if code in ('invalid_ticket', 'ticket_used', 'ticket_expired', 'invalid_proof', 'seat_used', 'seat_in_use'):
        return 'invalid_ticket'
    if code in ('recorder_unavailable', 'content_mismatch', 'udp_unavailable'):
        return code
    return 'unavailable'


def integer(value, lo, hi):
    return type(value) is int and lo <= value <= hi


def vector(value, size, bound):
    return type(value) is list and len(value) == size and all(integer(n, -bound, bound) for n in value)


def pose(msg):
    need(vector(msg.get('position_mm'), 3, SAFE_INT) and vector(msg.get('facing_milli'), 2, 1000))


def actor(msg):
    pose(msg)
    need(isinstance(msg.get('mode'), str) and 0 < len(msg['mode']) <= 64)
    need(vector(msg.get('motion'),9,2000000))


class RankProtocol(QuicConnectionProtocol):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.handshake = None
        self.phase = 'before_hello'
        self.partial = bytearray()
        self.partial_since = None
        self.limit = WIRE_LIMIT
        self.frames = asyncio.Queue(maxsize=4)  # challenge, seated, paired, terminal sentinel
        self.failure = None
        self.field_enabled = False
        self.desk = False
        self.seasonal = False
        self.field_state = 'off'
        self.setup_bytes = bytearray()
        self.latest = None
        self.reveal_requested = False
        self.panel_refill = 0.
        self.panel_tokens = 8.
        self.fx_parts = set()   # Follow-up parts taken for the newest view's tick.
        self.fx_lines = []
        self.confirmed = self.confirmation_sent = 0
        self.frame_available = asyncio.Event()
        self.last_tick = -1
        self.last_seq = 0
        self.next_move = 0.0
        self.pending_move = None
        self.last_edge = None
        self.next_duplicate = 0.0
        self.move_credit = 4.
        self.move_refill = 0.
        self.paired_notified = False
        # Lasting world changes arrive on a reliable stream the worker opens, and
        # go to the game in order, none dropped (unlike a view, which a newer one replaces).
        self.world_bytes = bytearray()
        self.world_lines = collections.deque()
        self.world_waiting = 0
        # Version 10 (view-wire-v10.md): the JSON of the views read and of their parts, to read later ones on; the
        # newest view read and which of its parts are held, which the seat tells the worker.
        self.views_read = collections.OrderedDict()
        self.parts_read = {}
        self.seen = self.seen_parts = 0
        self.told = (0, 0)
        self.last_word = 0.0
        self.world_reader = view_wire.WorldReader()

    def transmit(self):
        # A fighter sends inputs all the time: its acknowledgements ride on them, or go alone
        # after 20 ms (QUIC allows 25). Pinned aioquic sends each in a packet of its own after
        # 1 ms, and those were half of what a full match's worker had to read.
        if self.field_state == 'ready' and not self.desk:
            self._quic._ack_delay = .02
            space = self._quic._spaces[Epoch.ONE_RTT]
            if space.ack_at is not None and self._quic._datagrams_pending:
                space.ack_at = min(space.ack_at, self._loop.time())
        super().transmit()

    def finish(self, state):
        if self.failure is None:
            self.failure = Failure(state)
            self.frames.put_nowait(None)

    def send(self, message, before, after):
        if self.failure:
            raise self.failure
        need(self.phase == before and not self.partial)
        raw = encode(dict(v=VERSION, **message))
        need(len(raw) <= self.limit)
        self.phase = after
        self.quic_connection.send_stream_data(0, raw)
        self.transmit()

    def feed(self, data):
        start = 0
        while start < len(data):
            # In particular, no bytes of 'seated' may precede our admit.
            need(self.phase not in ('before_hello', 'before_admit'))
            nl = data.find(b'\n', start)
            end = len(data) if nl < 0 else nl
            need(len(self.partial) + end - start + 1 <= self.limit)
            if not self.partial:
                self.partial_since = asyncio.get_running_loop().time()
            self.partial.extend(data[start:end])
            if nl < 0:
                return
            msg = obj_from(self.partial)
            self.partial.clear()
            self.partial_since = None
            need(type(msg.get('v')) is int and msg['v'] == VERSION)
            if msg.get('op') == 'error':
                need(msg.keys() == {'v', 'op', 'code'} and isinstance(msg['code'], str))
                raise Failure(rejection(msg['code']))
            if msg.get('op') == 'ended':
                # The worker committed the match's final record. Standings come
                # from the sealed result; this only says who left the field.
                need(self.phase == 'live' and self.field_state == 'ready'
                     and msg.keys() == {'v', 'op', 'tick', 'reason', 'departed'} and integer(msg['tick'], 1, MATCH_TICKS)
                     and msg['reason'] in ('depletion', 'all_depleted', 'withdrawal', 'timeout')
                     and type(msg['departed']) is list and len(msg['departed']) <= ROSTER
                     and all(type(row) is list and len(row) == 3 and integer(row[0], 0, ROSTER - 1)
                             and row[1] in ('voluntary', 'impact', 'wound') and integer(row[2], -1, ROSTER - 1) and row[2] != row[0]
                             for row in msg['departed'])
                     and len({row[0] for row in msg['departed']}) == len(msg['departed']))
                if self.latest is not None:
                    # The final view precedes the ending.
                    emit(dict(self.latest, confirmed=self.confirmed))
                    self.latest = None
                emit(dict(v=1, op='ended', tick=msg['tick'], reason=msg['reason'], departed=msg['departed']))
                raise Failure('ended')
            need(self.phase in ('challenge', 'seated', 'paired') and msg.get('op') == self.phase)
            if self.phase == 'challenge':
                need(msg.keys() == {'v', 'op', 'nonce'})
                item = nonce_bytes(msg['nonce'])
                self.phase = 'before_admit'
            else:
                need(msg.keys() == {'v', 'op', 'fixture', 'seat'})
                need(msg['fixture'] == self.fixture and msg['seat'] == self.public_seat, 'invalid_ticket')
                item = self.phase
                self.phase = 'paired' if item == 'seated' else 'live'
            self.frames.put_nowait(item)
            start = nl + 1

    def play_command(self, msg):
        need(not self.failure and self.field_enabled and self.paired_notified and self.phase == 'live')
        need(integer(msg.get('v'), 1, 1))
        if msg.get('op') == 'enter':
            need(msg.keys() == {'op', 'v'} and self.field_state == 'off')
            self.field_state = 'entering'
            if self.seat in SEATS and os.name == 'nt' and os.environ.get('APPDATA'):
                prepare_lazy_scene(Path(os.environ['APPDATA']), FIELD_SCENE_SOURCES)
            entry = dict(msg, input_format=INPUT_FORMAT, view_format='base-v10')
            self.quic_connection.send_stream_data(4, encode(entry))
            self.transmit()
            return
        if msg.get('op') == 'deployed':
            need(msg.keys() == {'op','v'} and self.field_state == 'loading')
            self.field_state = 'deployed'
            self.quic_connection.send_stream_data(4,encode(msg))
            self.transmit()
            return
        if msg.get('op') == 'desk':
            need(self.desk and self.seat in DESKS and self.field_state == 'ready')
            need(integer(msg.get('seq'), 1, 2**31 - 1) and len(encode(msg)) <= 512
                 and msg.get('action') in ('assess', 'report', 'relay', 'guide', 'order', 'cancel', 'scan', 'vision'))
            self.quic_connection.send_stream_data(4, encode(msg))
            self.transmit()
            return
        need(not self.desk and self.seat in SEATS)
        if msg.get('op') == 'reveal':
            # Local pipe only. Views buffered while Godot loaded the field
            # cannot say whether this fighter is still in play.
            need(msg.keys() == {'op', 'v'} and self.field_state == 'ready')
            self.reveal_requested = True
            return
        if msg.get('op') in ('panel', 'bank', 'call', 'tune'):
            # A key of the hand, a Shooter slot's whole tuning, or a loose Viper's saved
            # routes from the field menu: reliable, on the entry stream. The worker and Rust decide what applies.
            need(self.field_state == 'ready')
            if msg['op'] == 'panel' and 'sight' in msg:
                need(msg.keys() == {'op', 'v', 'edge', 'sight', 'reach'} and integer(msg['edge'], 99, 100)
                     and vector(msg['sight'], 3, 1000) and 980100 <= sum(n*n for n in msg['sight']) <= 1020100
                     and integer(msg['reach'], 0, 65535))
            elif msg['op'] == 'panel':
                # 56..91: the Shooter panel's keys; 96..104: F, Z, C, Ctrl+Z, Ctrl+C and the wheel.
                need(msg.keys() == {'op', 'v', 'edge'} and (integer(msg['edge'], 56, 91) or integer(msg['edge'], 96, 112)))
            elif msg['op'] == 'tune':
                # Only to a server whose world feed offered it: the 0.1.1 one ends the seat.
                need(msg.keys() == {'op', 'v', 'slot', 'shares', 'pieces', 'tracking'} and integer(msg['slot'], 0, 7)
                     and type(msg['shares']) is list and len(msg['shares']) == 3 and all(integer(n, 1, 8) for n in msg['shares'])
                     and sum(msg['shares']) == 12 and integer(msg['pieces'], 1, 27) and msg['pieces'] in (1, 8, 27)
                     and integer(msg['tracking'], 0, 4))
            elif msg['op'] == 'call':
                need(msg.keys() == {'op', 'v', 'aim', 'left'} and integer(msg['left'], 0, 1)
                     and vector(msg['aim'], 3, 1000) and abs(msg['aim'][2]) <= 854
                     and 980100 <= sum(n*n for n in msg['aim']) <= 1020100)
            else:
                need(msg.keys() == {'op', 'v', 'slot', 'old', 'mapping', 'routes'} and integer(msg['slot'], 0, 7)
                     and integer(msg['old'], 1, 64) and type(msg['mapping']) is list and len(msg['mapping']) == msg['old']
                     and type(msg['routes']) is list and 1 <= len(msg['routes']) <= 64
                     and all(integer(n, 0, len(msg['routes']) - 1) for n in msg['mapping'])
                     and all(type(route) is list and len(route) == 2
                             and all(type(plane) is list and len(plane) <= 9
                                     and all(type(p) is list and len(p) == 2 and integer(p[0], 0, 1000)
                                             and integer(p[1], -500, 500) for p in plane) for plane in route)
                             for route in msg['routes'])
                     and len(encode(msg)) <= PANEL_LINE_LIMIT)
            now = asyncio.get_running_loop().time()
            # Match the worker's bounded queue and rate. Quickly closing
            # a panel and marking must not lose the second key.
            self.panel_tokens = min(8., self.panel_tokens + (now - self.panel_refill) * 10.)
            self.panel_refill = now
            if self.panel_tokens >= 1.:
                self.panel_tokens -= 1.
                self.quic_connection.send_stream_data(4, encode(msg))
                self.transmit()
            return
        need(self.field_state == 'ready' and msg.keys() == {'op', 'v', 'seq', 'move', 'aim', 'buttons', 'hands', 'presses', 'cycles', 'sight', 'reach'})
        need(integer(msg['reach'], 0, 65535))
        need(msg['op'] == 'move' and integer(msg['seq'], 1, SAFE_INT))
        need(vector(msg['move'], 2, 1000) and vector(msg['aim'], 3, 1000) and integer(msg['buttons'], 0, 127))
        need(integer(msg['hands'], 0, 15) and integer(msg['presses'], 0, 255) and integer(msg['cycles'], 0, 255))
        need(vector(msg['sight'], 3, 1000) and 980100 <= sum(n*n for n in msg['sight']) <= 1020100)
        if msg['seq'] <= self.last_seq:
            return
        self.last_seq = msg['seq']
        # Pipe delivery can bunch two valid samples into one send interval.
        # Coalesce as the worker does, retaining short dash, jump and bailout taps.
        if self.pending_move is not None:
            self.pending_move = dict(msg, buttons=msg['buttons'] | (self.pending_move['buttons'] & 35))
            return
        self.pending_move = msg
        loop = asyncio.get_running_loop()
        if loop.time() < self.next_move:
            loop.call_at(self.next_move, self.flush_move)
        else:
            self.flush_move()

    def flush_move(self):
        msg, self.pending_move = self.pending_move, None
        now = asyncio.get_running_loop().time()
        self.next_move = now + 1 / 120
        # aioquic queues unsent datagrams even under congestion. Never add
        # another unreliable input behind one still waiting for packet space.
        # Every move also names the newest view read, so the worker builds on what the seat holds.
        packet = view_wire.MOVE.pack(view_wire.MOVE_TAG, msg['seq'], *msg['move'], *msg['aim'], msg['buttons'], msg['hands'],
                                     msg['presses'], msg['cycles'], *msg['sight'], msg['reach'], self.seen, self.seen_parts)
        self.told, self.last_word = (self.seen, self.seen_parts), now
        self.send_latest(msg['seq'],packet)
        # Reserve the newest input first. At 120 inputs/s the worker has no
        # room for copies. Charge scheduled copies even if later superseded.
        elapsed = now - self.move_refill
        self.move_refill = now
        self.move_credit = max(0., min(4., self.move_credit + elapsed * 120.) - 1.)
        edge = (msg['presses'], msg['cycles'], msg['hands'], msg['buttons'] & 99)
        changed = edge != self.last_edge
        self.last_edge = edge
        if changed and now >= self.next_duplicate and self.move_credit >= 1.:
            self.next_duplicate = now + .1
            self.move_credit -= 1.
            self.send_latest(msg['seq'],packet)
        # At ordinary look and renewal rates there is room for the same
        # four packets as a press. Spread them within a tick so a two-packet
        # gap plus a delayed neighbor can still leave a timely copy.
        delays = (.004, .009, .014) if not changed and elapsed >= .040 else (.010, .024)
        for after in delays:
            if self.move_credit < 1.:
                break
            self.move_credit -= 1.
            asyncio.get_running_loop().call_later(after,self.send_latest,msg['seq'],packet)

    def send_latest(self, seq, packet):
        if self.failure or self.phase!='live' or self.field_state!='ready' or not self.confirmed < seq == self.last_seq:
            return
        pending = self.quic_connection._datagrams_pending
        if pending:
            # Only movement uses datagrams in this connection direction.
            # A rate-limited backup must not occupy the newest input's slot.
            pending[-1] = packet
        else:
            self.quic_connection.send_datagram_frame(packet)
        self.transmit()

    def setup_data(self, event):
        if self.field_state == 'ready' and not event.data and event.end_stream:
            return
        need(self.field_state in ('entering','deployed') and len(self.setup_bytes) + len(event.data) <= FIELD_LINE_LIMIT)
        self.setup_bytes.extend(event.data)
        if b'\n' not in self.setup_bytes:
            need(not event.end_stream)
            return
        need(self.setup_bytes.endswith(b'\n') and self.setup_bytes.count(b'\n') == 1)
        msg = obj_from(self.setup_bytes[:-1])
        self.setup_bytes.clear()
        # Each role must be bound to the same installed field and seat we proved.
        slug, _, conditions = msg['map_id'].partition('.') if isinstance(msg.get('map_id'), str) else ('', '', '')
        need(integer(msg.get('v'), 1, 1) and slug == self.slug)
        if self.field_state == 'deployed':
            need(msg.keys()=={'op','v','map_id'} and msg['op']=='conditions' and conditions in FIELD_CONDITIONS)
            emit(msg)
            self.field_state = 'ready'
            self.world_drain()
            return
        need(msg.get('op') == 'field' and (conditions in FIELD_CONDITIONS or self.seasonal and msg['map_id']==slug))
        if 'role' in msg:
            need(msg.keys() == {'v','op','map_id','role','team','seat'} and integer(msg['team'],0,3))
            if self.seat in DESKS:
                need(msg['role'] == 'operator' and msg['team'] == DESKS.index(self.seat) and integer(msg['seat'],-1,-1))
            else:
                need(msg['role'] == 'out' and integer(msg['seat'],0,ROSTER-1) and msg['seat'] == SEATS.index(self.seat))
            self.desk = True
            emit(msg)
            self.field_state = 'loading' if self.seasonal else 'ready'
            self.world_drain()
            return
        need(self.seat in SEATS)
        need(msg.keys() == {'v', 'op', 'map_id', 'seat', 'position_mm', 'facing_milli', 'teams', 'looks', 'squads', 'fighters', 'mobility', 'fitting',
                            'practice'})
        # Frozen's Practice: the game shows no clock or scoreboard and expects no result.
        need(type(msg['practice']) is bool)
        fitting = msg['fitting']
        need(type(fitting) is dict and fitting.keys() - {'viper_paths','gun_recipes','scope_defaults'} == {'main_on_left','main','sub','main_forms','sub_forms','stats'}
             and ('scope_defaults' not in fitting or (type(fitting['scope_defaults']) is list and len(fitting['scope_defaults']) == 2
                                                      and all(type(s) is dict and s.keys() == {'Egret','Lightning','Ibis'}
                                                              and all(integer(v,1,16) for v in s.values()) for s in fitting['scope_defaults'])))
             and ('gun_recipes' not in fitting or (type(fitting['gun_recipes']) is list and len(fitting['gun_recipes']) == 2))
             and ('viper_paths' not in fitting or (type(fitting['viper_paths']) is list and len(fitting['viper_paths']) == 8))
             and type(fitting['main_on_left']) is bool
             and all(type(bank) is list and len(bank)==4 and all(isinstance(chip,str) and len(chip)<=32 for chip in bank)
                     for bank in (fitting['main'],fitting['sub'],fitting['main_forms'],fitting['sub_forms']))
             and type(fitting['stats']) is dict and len(fitting['stats']) <= 8
             and all(isinstance(key,str) and len(key) <= 16 and integer(value,0,40) for key,value in fitting['stats'].items()))
        need(integer(msg['mobility'],1,40))
        # Each fighter's squad by seat, the squads' and fighters' names, and the looks this
        # seat is given before play: its own, its squad mates' and, in Practice, the generated fighters'.
        teams = msg['teams']
        need(type(teams) is list and 2 <= len(teams) <= ROSTER and all(integer(squad, 0, 3) for squad in teams)
             and type(msg['squads']) is list and 2 <= len(msg['squads']) <= 4 and max(teams) < len(msg['squads'])
             and type(msg['fighters']) is list and len(msg['fighters']) == len(teams)
             and type(msg['looks']) is list and len(msg['looks']) == len(teams)
             and all(look is None or type(look) is dict for look in msg['looks']))
        need(all(type(pair) is list and len(pair) == 2 and
                 all(isinstance(name,str) and 0 < len(name) <= 96 for name in pair) for key in ('squads','fighters') for pair in msg[key]))
        need(integer(msg['seat'], 0, len(teams) - 1) and msg['seat'] == SEATS.index(self.seat) and type(msg['looks'][msg['seat']]) is dict)
        pose(msg)
        need(len(encode(msg)) <= FIELD_LINE_LIMIT)
        emit(msg)
        self.field_state = 'loading' if self.seasonal else 'ready'
        self.world_drain()

    def world_data(self, event):
        # The worker's only unidirectional stream. It never ends while the seat lives.
        need(self.field_state in ('entering', 'deployed', 'ready') and not event.end_stream)
        try:
            # Records in, version 9's lines out: desk pages and looks come deflated on the last of their kind.
            # No more than the seat may still hold: past it the seat fails anyway.
            room = WORLD_QUEUE_LIMIT - self.world_waiting - len(self.world_bytes)
            self.world_bytes.extend(b''.join(self.world_reader.feed(event.data, room)))
        except view_wire.Refused as error:
            raise Failure() from error
        need(len(self.world_reader.buffer) <= view_wire.FEED_REPLY + view_wire.RECORD.size)
        self.world_drain()

    def world_drain(self):
        if self.field_state != 'ready':
            # Streams are independent: this one can overtake the field's setup.
            need(len(self.world_bytes) <= WORLD_QUEUE_LIMIT)
            return
        while (end := self.world_bytes.find(b'\n')) >= 0:
            need(0 < end <= WORLD_LINE_LIMIT)
            row = json.loads(bytes(self.world_bytes[:end]))
            del self.world_bytes[:end + 1]
            need(type(row) is list and len(row) == 4 and integer(row[0], 1, 2**32-1) and integer(row[2], 1, 4096)
                 and integer(row[1], 1, row[2]) and isinstance(row[3], str) and 0 < len(row[3]) <= WORLD_LINE_LIMIT)
            self.world_waiting += end
            need(self.world_waiting <= WORLD_QUEUE_LIMIT)
            self.world_lines.append((end, dict(v=1, op='world', place=row[0], part=row[1], parts=row[2], text=row[3])))
        need(len(self.world_bytes) <= WORLD_LINE_LIMIT)
        self.frame_available.set()

    def snapshot(self, data):
        if self.field_state in ('entering','deployed'):
            return  # The independent reliable setup can arrive later.
        need(self.field_state == 'ready' and not self.desk and len(data) <= DATAGRAM_LIMIT)
        if len(data)==9 and data[:1]==b'A':
            ack, = struct.unpack('!Q',data[1:])
            need(integer(ack,1,SAFE_INT))
            if ack>self.confirmed:
                self.confirmed = ack
                self.frame_available.set()
            return
        if data[:1] in (view_wire.VIEW, view_wire.PART):
            # Version 9's JSON deflated on a view (and parts) this seat holds; one on a base it does not hold is
            # dropped as a lost one would be. zlib bounds it and refuses one on another base or damaged.
            try:
                data = view_wire.read(data, self.held)[4]
            except view_wire.Unheld:
                return
            except view_wire.Refused as error:
                raise Failure() from error
        else:
            # Version 9's JSON, plain where deflating it was not shorter; nothing else is accepted.
            need(data[:1] == view_wire.PLAIN)
        row = json.loads(data)
        if type(row) is list and len(row)==3:
            # [tick, part, items]: the rest of that tick's Trigger projection.
            need(integer(row[0],0,SAFE_INT) and integer(row[1],1,FX_PARTS) and type(row[2]) is list and row[2]
                 and all(type(item) is list and item and type(item[0]) is str for item in row[2]))
            if row[0]==self.last_tick and row[1] not in self.fx_parts:
                self.fx_parts.add(row[1])
                self.fx_lines.append(dict(v=1,op='fx',tick=row[0],fx=row[2]))
                if row[0] in self.views_read:
                    self.parts_read.setdefault(row[0], {})[row[1]] = data
                    if row[0] == self.seen:
                        self.seen_parts |= 1 << (row[1] - 1)
                        self.tell()
                self.frame_available.set()
            return
        need(type(row) is list and len(row)==11)
        keys = ('position_mm','facing_milli','mode','motion')
        # The other fighters in view, nearest first: [seat, position, facing, mode, motion],
        # or [seat] alone when the pose follows in a part of this tick.
        seen = row[9]
        need(type(seen) is list and len(seen) < ROSTER
             and all(type(c) is list and len(c) in (1,5) and integer(c[0],0,ROSTER-1) for c in seen)
             and len({c[0] for c in seen}) == len(seen))
        msg = dict(v=1,op='frame',tick=row[0],ack=row[1],applied=row[2],intent_seq=row[3],intent_tick=row[4],**dict(zip(keys,row[5:9],strict=True)),
                   contacts=[dict(seat=c[0]) if len(c)==1 else dict(seat=c[0],**dict(zip(keys,c[1:],strict=True))) for c in seen],
                   arms=row[10])
        arms = msg['arms']
        # The worker's Trigger projection is already filtered for this seat.
        need(arms is None or (type(arms) is dict and arms.keys() == {'tick','trion','hands','peers','fx'}
                              and integer(arms['tick'],0,SAFE_INT)
                              and type(arms['trion']) is list and len(arms['trion'])==8
                              and all(integer(n,0,1_000_000) for n in arms['trion'])
                              and type(arms['hands']) is list and len(arms['hands'])==2
                              and type(arms['peers']) is list and len(arms['peers']) < ROSTER
                              and all(type(p) is list and len(p)==2 and integer(p[0],0,ROSTER-1)
                                      and type(p[1]) is list and len(p[1])==2 for p in arms['peers'])
                              and type(arms['fx']) is list))
        need(integer(msg['tick'], 0, SAFE_INT) and integer(msg['ack'], 0, SAFE_INT))
        need(integer(msg['applied'],0,msg['tick']))
        need(integer(msg['intent_seq'],0,msg['ack']) and integer(msg['intent_tick'],0,msg['applied']))
        if msg['tick'] <= self.last_tick:
            return
        actor(msg)
        for contact in msg['contacts']:
            if len(contact) > 1:
                actor(contact)
        self.last_tick = msg['tick']
        self.fx_parts.clear()
        self.fx_lines.clear()
        # Kept as received, the base of what the worker builds next once it hears of it.
        self.views_read[msg['tick']] = data
        while len(self.views_read) > VIEWS_KEPT:
            gone, _ = self.views_read.popitem(last=False)
            self.parts_read.pop(gone, None)
        self.seen, self.seen_parts = msg['tick'], 0
        self.tell()
        self.confirmed = max(self.confirmed,msg['ack'])
        # RTT comes from this authenticated connection, in seconds. This hint
        # only dates a render pose. It is never sent back to the match worker.
        msg['transit_ms'] = round(min(.15,self._quic._loss._rtt_smoothed/2)*1000)
        if self.reveal_requested:
            msg['reveal'] = True
        self.latest = msg
        self.frame_available.set()

    def held(self, tick):
        view = self.views_read.get(tick)
        return None if view is None else (view, self.parts_read.get(tick, {}))

    def tell(self):
        """`seen` alone when no move has carried it for 100 ms, at most 10 a second: an idle seat sends no moves."""
        now = asyncio.get_running_loop().time()
        if (self.seen, self.seen_parts) != self.told and now - self.last_word >= .1 and not self.quic_connection._datagrams_pending:
            self.quic_connection.send_datagram_frame(view_wire.SEEN.pack(view_wire.SEEN_TAG, self.seen, self.seen_parts))
            self.told, self.last_word = (self.seen, self.seen_parts), now
            self.transmit()

    async def publish(self):
        # One in-flight pipe write and one replaceable complete snapshot.
        while True:
            await self.frame_available.wait()
            self.frame_available.clear()
            while self.world_lines:
                size, line = self.world_lines.popleft()
                self.world_waiting -= size
                await asyncio.to_thread(emit, line)
            msg, self.latest = self.latest, None
            ack = self.confirmed
            if msg is not None:
                msg['confirmed'] = ack
                if msg.get('reveal'):
                    self.reveal_requested = False
                await asyncio.to_thread(emit, msg)
            elif ack>self.confirmation_sent:
                await asyncio.to_thread(emit, dict(op='confirmed',ack=ack))
            self.confirmation_sent = ack
            # After their view: the game adds them to the view of the same tick.
            lines, self.fx_lines = self.fx_lines, []
            for line in lines:
                await asyncio.to_thread(emit, line)

    def quic_event_received(self, event):
        if isinstance(event, HandshakeCompleted):
            self.handshake = event
        if isinstance(event, ConnectionTerminated):
            self.finish({0x109:'invalid_ticket', 0x10a:'recorder_unavailable', 0x10b:'stopped'}.get(event.error_code, 'unavailable'))
        elif isinstance(event, (DatagramFrameReceived, StreamReset, StopSendingReceived, StreamDataReceived)):
            if self.failure:
                return
            try:
                if isinstance(event, DatagramFrameReceived):
                    self.snapshot(event.data)
                    return
                if isinstance(event, StreamDataReceived) and event.stream_id == 4:
                    self.setup_data(event)
                    return
                if isinstance(event, StreamDataReceived) and event.stream_id % 4 == 3:
                    self.world_data(event)
                    return
                need(isinstance(event, StreamDataReceived) and event.stream_id == 0)
                self.feed(event.data)
                if event.end_stream:
                    self.finish('unavailable')
                    self.close(error_code=1)
            except Exception as exc:
                self.finish(exc.state if isinstance(exc, Failure) else 'unavailable')
                self.close(error_code=1)
            return
        super().quic_event_received(event)

    async def receive(self):
        frame = await self.frames.get()
        if frame is None:
            raise self.failure
        return frame


async def session(g, key, prepared, active):
    # QUIC uses TLS 1.3. Never load a session ticket or write before the
    # verified handshake; disable the preferred-address path as in seat_bridge.
    cfg = QuicConfiguration(is_client=True, server_name=g['worker_host'], alpn_protocols=[ALPN],
                            cadata=g['worker_ca_pem'].encode('ascii'), verify_mode=ssl.CERT_REQUIRED,
                            idle_timeout=20, max_data=131072, max_stream_data=65536,
                            max_datagram_frame_size=1200,
                            migrate_to_preferred_address=False)
    status('connecting')
    connected = False
    try:
        async with asyncio.timeout(10) as deadline:
            async with connect(g['worker_host'], g['worker_port'], configuration=cfg, create_protocol=RankProtocol,
                               wait_connected=True) as protocol:
                connected = True
                tls = protocol.handshake
                need(tls and tls.alpn_protocol == ALPN and not tls.session_resumed and not tls.early_data_accepted)
                need(tls.peer_certificates and tls.peer_certificates[0].fingerprint(hashes.SHA256()).hex() == g['worker_sha256'])
                active.append(protocol)
                protocol.field_enabled = True
                protocol.seasonal = g.get('terms_id') == 'seasonal-v1'
                protocol.slug = prepared[2]
                protocol.fixture, protocol.public_seat, protocol.limit = g['fixture'], g['seat'], prepared[-1]
                protocol.seat = (SEATS+DESKS)[(SEASON_FIGHTERS+SEASON_DESKS).index(g['seat'])] if protocol.seasonal else g['seat']
                protocol.send({'op': 'hello'}, 'before_hello', 'challenge')
                nonce = await protocol.receive()
                ticket = g['ticket']
                signed = b'trigger-on/seat-proof/v1\x00' + nonce + hashlib.sha256(ticket.encode('ascii')).digest()
                protocol.send({'op': 'admit', 'ticket': ticket, 'proof': b64(key.sign(signed))}, 'before_admit', 'seated')
                need(await protocol.receive() == 'seated')
                status('seated')
                deadline.reschedule(None)
                while True:
                    try:
                        frame = await asyncio.wait_for(protocol.receive(), 5)
                    except TimeoutError:
                        since = protocol.partial_since
                        need(since is None or asyncio.get_running_loop().time() - since < 10)
                        await asyncio.wait_for(protocol.ping(), 4)
                    else:
                        need(frame == 'paired')
                        protocol.paired_notified = True
                        status('paired')
    except (TimeoutError, OSError) as exc:
        # A TLS alert / explicit QUIC close isn't evidence of a blocked UDP path.
        if isinstance(exc, (ssl.SSLError, ConnectionError)) and not isinstance(exc, ConnectionRefusedError):
            raise Failure() from None
        raise Failure('unavailable' if connected else 'udp_unavailable') from None


def read_pipe(loop, queue, fd):
    # Backpressure the blocking reader, not just the asyncio queue: at
    # most one cross-thread delivery can be pending, even on a pipe flood.
    try:
        with os.fdopen(fd, 'rb') as pipe:
            while True:
                line = pipe.readline(PIPE_LIMIT + 1)
                asyncio.run_coroutine_threadsafe(queue.put(line), loop).result()
                if not line or len(line) > PIPE_LIMIT or not line.endswith(b'\n'):
                    return
    except OSError:
        try:
            asyncio.run_coroutine_threadsafe(queue.put(b''), loop).result()
        except RuntimeError:
            pass
    except Exception:
        pass  # loop closed or delivery cancelled during shutdown


async def command(queue, seconds):
    raw = await asyncio.wait_for(queue.get(), seconds)
    if not raw:
        raise ParentClosed()
    need(len(raw) <= PIPE_LIMIT and raw.endswith(b'\n'))
    return obj_from(raw[:-1])


async def run(binding):
    loop = asyncio.get_running_loop()
    queue = asyncio.Queue(maxsize=3)
    threading.Thread(target=read_pipe, args=(loop, queue, os.dup(sys.stdin.fileno())), daemon=True).start()
    prepared = prepare(await command(queue, 20))
    key = Ed25519PrivateKey.generate()
    public = key.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    emit({'op': 'key', 'public_key': b64(public), 'version': VERSION, 'content_sha256': prepared[3]})
    g = allocation(await command(queue, 60), prepared, binding)
    active = []

    async def commands():
        while True:
            msg = await command(queue, None)
            need(active)
            active[0].play_command(msg)

    async def publisher():
        while not active:
            await asyncio.sleep(0.05)
        await active[0].publish()

    transport = asyncio.create_task(session(g, key, prepared, active))
    parent = asyncio.create_task(commands())
    output = asyncio.create_task(publisher())
    try:
        done, _ = await asyncio.wait((parent, transport, output), return_when=asyncio.FIRST_COMPLETED)
        for task in done:
            await task
    finally:
        parent.cancel()
        transport.cancel()
        output.cancel()
        await asyncio.gather(parent, transport, output, return_exceptions=True)


def main(binding=None) -> int:
    logging.disable(logging.CRITICAL)
    try:
        asyncio.run(run(binding))
        return 0
    except ParentClosed:
        return 0
    except Exception as exc:
        try:
            status(exc.state if isinstance(exc, Failure) else 'unavailable')
        except OSError:
            pass
        return 1
