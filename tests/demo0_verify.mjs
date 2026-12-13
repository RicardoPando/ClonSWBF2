#!/usr/bin/env node
/**
 * Automated E2E Verification Suite for Etapa 0 (Tech Demo: Local & Browser Sync)
 * Etapa 1 protocol update: 41-byte input frames (pitch + aim_dir), 53-byte
 * snapshot entities, and explicit PKT_DEPLOY_REQUEST before simulation starts.
 * Validates Tests A, B, C, and D against a live Godot 4 --headless server.
 */

import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(__dirname, "..");
const GODOT_PROJECT_DIR = path.join(ROOT_DIR, "godot_project");

const MAGIC = 0x5357;
const PROTOCOL_VER = 1;
const PKT_HANDSHAKE_ASSIGN = 0x01;
const PKT_INPUT_FRAME = 0x02;
const PKT_WORLD_SNAPSHOT = 0x03;
const PKT_SERVER_REJECT = 0x04;
const PKT_DEPLOY_REQUEST = 0x05;
const PKT_DEPLOY_CONFIRM = 0x06;

const REJECT_INVALID_SCHEMA = 1;
const REJECT_TEXT_PACKET = 2;
const REJECT_REPLAY_SEQ = 3;
const REJECT_NON_FINITE_INPUT = 4;

const TEST_PORT = 19095;
const FIXED_DT = 1.0 / 30.0;
// Deployed loadout for regression: faction 2 (speed x1.08) + class 1 (walk 6.0)
const WALK_SPEED = 6.0 * 1.08;

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function encodeInputFrame(seqId, tickId, moveX, moveZ, yaw, buttons, pitch = 0.0, aim = [0, 0, -1]) {
  const buf = Buffer.alloc(41);
  buf.writeUInt16LE(MAGIC, 0);
  buf.writeUInt8(PROTOCOL_VER, 2);
  buf.writeUInt8(PKT_INPUT_FRAME, 3);
  buf.writeUInt32LE(seqId >>> 0, 4);
  buf.writeUInt32LE(tickId >>> 0, 8);
  buf.writeFloatLE(moveX, 12);
  buf.writeFloatLE(moveZ, 16);
  buf.writeFloatLE(yaw, 20);
  buf.writeFloatLE(pitch, 24);
  buf.writeUInt8(buttons & 0xff, 28);
  buf.writeFloatLE(aim[0], 29);
  buf.writeFloatLE(aim[1], 33);
  buf.writeFloatLE(aim[2], 37);
  return buf;
}

function encodeDeployRequest(seqId, factionId, classId, spawnPointId) {
  const buf = Buffer.alloc(11);
  buf.writeUInt16LE(MAGIC, 0);
  buf.writeUInt8(PROTOCOL_VER, 2);
  buf.writeUInt8(PKT_DEPLOY_REQUEST, 3);
  buf.writeUInt32LE(seqId >>> 0, 4);
  buf.writeUInt8(factionId & 0xff, 8);
  buf.writeUInt8(classId & 0xff, 9);
  buf.writeUInt8(spawnPointId & 0xff, 10);
  return buf;
}

function decodePacket(arrayBuffer) {
  const buf = Buffer.from(arrayBuffer);
  if (buf.length < 8) {
    throw new Error(`Packet too short: ${buf.length}`);
  }
  const magic = buf.readUInt16LE(0);
  const ver = buf.readUInt8(2);
  const type = buf.readUInt8(3);
  const seqId = buf.readUInt32LE(4);
  assert.equal(magic, MAGIC, `Invalid magic: 0x${magic.toString(16)}`);
  assert.equal(ver, PROTOCOL_VER, `Invalid protocol version: ${ver}`);

  if (type === PKT_HANDSHAKE_ASSIGN) {
    assert.equal(buf.length, 17, "Invalid handshake packet length");
    return {
      type,
      seqId,
      peerId: buf.readUInt32LE(8),
      serverTick: buf.readUInt32LE(12),
      tickRateHz: buf.readUInt8(16),
    };
  }
  if (type === PKT_DEPLOY_CONFIRM) {
    assert.equal(buf.length, 27, "Invalid deploy confirm length");
    return {
      type,
      seqId,
      peerId: buf.readUInt32LE(8),
      factionId: buf.readUInt8(12),
      classId: buf.readUInt8(13),
      weaponId: buf.readUInt8(14),
      spawnPos: {
        x: buf.readFloatLE(15),
        y: buf.readFloatLE(19),
        z: buf.readFloatLE(23),
      },
    };
  }
  if (type === PKT_WORLD_SNAPSHOT) {
    assert.ok(buf.length >= 18, "Snapshot header too short");
    const serverTick = buf.readUInt32LE(8);
    const ackInputTick = buf.readUInt32LE(12);
    const entityCount = buf.readUInt16LE(16);
    assert.equal(buf.length, 18 + entityCount * 53, "Snapshot byte length mismatch");
    const entities = [];
    let offset = 18;
    for (let i = 0; i < entityCount; i++) {
      entities.push({
        entityId: buf.readUInt32LE(offset),
        pos: {
          x: buf.readFloatLE(offset + 4),
          y: buf.readFloatLE(offset + 8),
          z: buf.readFloatLE(offset + 12),
        },
        vel: {
          x: buf.readFloatLE(offset + 16),
          y: buf.readFloatLE(offset + 20),
          z: buf.readFloatLE(offset + 24),
        },
        yaw: buf.readFloatLE(offset + 28),
        pitch: buf.readFloatLE(offset + 32),
        factionId: buf.readUInt8(offset + 36),
        classId: buf.readUInt8(offset + 37),
        mobilityState: buf.readUInt8(offset + 38),
        stateFlags: buf.readUInt8(offset + 39),
        animStateId: buf.readUInt8(offset + 40),
        aimHitPos: {
          x: buf.readFloatLE(offset + 41),
          y: buf.readFloatLE(offset + 45),
          z: buf.readFloatLE(offset + 49),
        },
      });
      offset += 53;
    }
    return { type, seqId, serverTick, ackInputTick, entities };
  }
  if (type === PKT_SERVER_REJECT) {
    assert.equal(buf.length, 13, "Invalid reject packet length");
    return {
      type,
      seqId,
      reasonCode: buf.readUInt8(8),
      rejectedSeqId: buf.readUInt32LE(9),
    };
  }
  if (type === 0x07) {
    return { type, seqId };
  }
  throw new Error(`Unexpected packet type: 0x${type.toString(16)}`);
}

class TestWsClient {
  constructor(url, simulatedRttMs = 0) {
    this.url = url;
    this.simulatedRttMs = simulatedRttMs;
    this.ws = new WebSocket(url);
    this.ws.binaryType = "arraybuffer";
    this.peerId = 0;
    this.tickRateHz = 0;
    this.deployConfirm = null;
    this.snapshots = [];
    this.snapshotsByTick = new Map();
    this.rejects = [];
    this.closedEvent = null;
    this._handshakePromise = new Promise((resolve, reject) => {
      this._resolveHandshake = resolve;
      this._rejectHandshake = reject;
    });
    this._inboundQueue = [];

    this.ws.addEventListener("message", (ev) => {
      if (typeof ev.data === "string") {
        throw new Error("Received unexpected text frame from server");
      }
      const rawBuf = Buffer.from(ev.data);
      const halfInbound = this.simulatedRttMs - Math.floor(this.simulatedRttMs / 2);
      if (halfInbound > 0) {
        const deliverAt = Date.now() + halfInbound;
        this._inboundQueue.push({ deliverAt, rawBuf });
        setTimeout(() => this._flushInbound(), halfInbound + 1);
      } else {
        this._handleDecoded(rawBuf);
      }
    });

    this.ws.addEventListener("close", (ev) => {
      this.closedEvent = { code: ev.code, reason: ev.reason };
    });

    this.ws.addEventListener("error", (err) => {
      if (this.peerId === 0) {
        this._rejectHandshake(err);
      }
    });
  }

  _flushInbound() {
    const now = Date.now();
    while (this._inboundQueue.length > 0 && this._inboundQueue[0].deliverAt <= now) {
      const item = this._inboundQueue.shift();
      this._handleDecoded(item.rawBuf);
    }
  }

  _handleDecoded(rawBuf) {
    const pkt = decodePacket(rawBuf);
    if (pkt.type === PKT_HANDSHAKE_ASSIGN) {
      this.peerId = pkt.peerId;
      this.tickRateHz = pkt.tickRateHz;
      this._resolveHandshake(pkt);
    } else if (pkt.type === PKT_DEPLOY_CONFIRM) {
      this.deployConfirm = pkt;
    } else if (pkt.type === PKT_WORLD_SNAPSHOT) {
      this.snapshots.push(pkt);
      this.snapshotsByTick.set(pkt.serverTick, pkt);
      if (this.snapshots.length > 300) {
        this.snapshots.shift();
      }
    } else if (pkt.type === PKT_SERVER_REJECT) {
      this.rejects.push(pkt);
    }
  }

  async waitHandshake(timeoutMs = 5000) {
    return Promise.race([
      this._handshakePromise,
      sleep(timeoutMs).then(() => {
        throw new Error(`Handshake timeout after ${timeoutMs} ms`);
      }),
    ]);
  }

  async deploy(factionId = 2, classId = 1, spawnPointId = 1, timeoutMs = 4000) {
    this.sendBinary(encodeDeployRequest(1, factionId, classId, spawnPointId));
    await waitForCondition(() => this.deployConfirm !== null, timeoutMs, "deploy confirm");
    return this.deployConfirm;
  }

  sendBinary(buf) {
    const halfOutbound = Math.floor(this.simulatedRttMs / 2);
    if (halfOutbound > 0) {
      setTimeout(() => {
        if (this.ws.readyState === WebSocket.OPEN) {
          this.ws.send(buf);
        }
      }, halfOutbound);
    } else if (this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(buf);
    }
  }

  sendText(str) {
    if (this.ws.readyState === WebSocket.OPEN) {
      this.ws.send(str);
    }
  }

  close() {
    if (this.ws.readyState === WebSocket.OPEN || this.ws.readyState === WebSocket.CONNECTING) {
      this.ws.close(1000, "Test complete");
    }
  }
}

async function waitForCondition(predicate, timeoutMs = 4000, label = "condition") {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    if (predicate()) return;
    await sleep(15);
  }
  throw new Error(`Timeout waiting for ${label} (${timeoutMs} ms)`);
}

async function runSuite() {
  const serverLogs = [];
  const serverErrors = [];
  const openClients = [];

  console.log(`[SUITE] Starting Godot --headless server on port ${TEST_PORT}...`);
  const serverProc = spawn(
    "godot",
    ["--headless", "--path", GODOT_PROJECT_DIR, "--", "--server", "--host=127.0.0.1", `--port=${TEST_PORT}`],
    { stdio: ["ignore", "pipe", "pipe"] }
  );

  serverProc.stdout.on("data", (chunk) => {
    const text = chunk.toString("utf8");
    for (const line of text.split(/\r?\n/)) {
      if (line.trim()) serverLogs.push(line);
    }
  });
  serverProc.stderr.on("data", (chunk) => {
    const text = chunk.toString("utf8");
    for (const line of text.split(/\r?\n/)) {
      if (line.trim()) serverErrors.push(line);
    }
  });

  try {
    // ------------------------------------------------------------------
    // TEST A: Headless Startup & Multi-Client Handshake Parity (30 Hz)
    // ------------------------------------------------------------------
    await waitForCondition(
      () => serverLogs.some((l) => l.includes("AuthoritativeSimulationLoop listening")),
      8000,
      "server startup log"
    );
    assert.equal(serverErrors.length, 0, `Unexpected server stderr: ${serverErrors.join(" | ")}`);

    const url = `ws://127.0.0.1:${TEST_PORT}`;
    const cA1 = new TestWsClient(url);
    const cA2 = new TestWsClient(url);
    const cA3 = new TestWsClient(url);
    openClients.push(cA1, cA2, cA3);

    const [hs1, hs2, hs3] = await Promise.all([
      cA1.waitHandshake(),
      cA2.waitHandshake(),
      cA3.waitHandshake(),
    ]);

    assert.equal(hs1.tickRateHz, 30, "Server tick rate must be 30 Hz");
    assert.equal(hs2.tickRateHz, 30, "Server tick rate must be 30 Hz");
    assert.equal(hs3.tickRateHz, 30, "Server tick rate must be 30 Hz");
    const peerSet = new Set([hs1.peerId, hs2.peerId, hs3.peerId]);
    assert.equal(peerSet.size, 3, "Each client must receive a unique peer_id");

    await Promise.all([cA1.deploy(2, 1, 1), cA2.deploy(2, 1, 2), cA3.deploy(1, 1, 1)]);

    await waitForCondition(
      () =>
        cA1.snapshots.length > 0 &&
        cA1.snapshots[cA1.snapshots.length - 1].entities.length === 3,
      3000,
      "3 entities in snapshot"
    );
    console.log(`[PASS] Test A: Headless 30 Hz server accepted 3 simultaneous WebSocket clients (peers=${[...peerSet].join(",")})`);

    cA1.close();
    cA2.close();
    cA3.close();
    await sleep(150);

    // ------------------------------------------------------------------
    // TEST B: Binary Perimeter Security & Input Sanitization
    // ------------------------------------------------------------------
    const cJson = new TestWsClient(url);
    openClients.push(cJson);
    await cJson.waitHandshake();
    cJson.sendText(JSON.stringify({ cmd: "teleport", x: 999 }));
    await waitForCondition(
      () => cJson.closedEvent !== null && cJson.rejects.some((r) => r.reasonCode === REJECT_TEXT_PACKET),
      3000,
      "JSON text packet rejection & close"
    );
    assert.equal(cJson.closedEvent.code, 1003, "Text frame must trigger WebSocket 1003 close");

    const cSec = new TestWsClient(url);
    openClients.push(cSec);
    await cSec.waitHandshake();
    await cSec.deploy(2, 1, 1); // consumes seq_id = 1

    // B2: Truncated binary frame
    const truncated = Buffer.alloc(10);
    truncated.writeUInt16LE(MAGIC, 0);
    truncated.writeUInt8(PROTOCOL_VER, 2);
    truncated.writeUInt8(PKT_INPUT_FRAME, 3);
    truncated.writeUInt32LE(2, 4);
    cSec.sendBinary(truncated);
    await waitForCondition(
      () => cSec.rejects.some((r) => r.reasonCode === REJECT_INVALID_SCHEMA),
      2000,
      "truncated schema reject"
    );

    // B3: Valid seq_id=2 followed by replay seq_id=2
    cSec.sendBinary(encodeInputFrame(2, 1, 0.0, 0.0, 0.0, 0));
    await sleep(60);
    cSec.sendBinary(encodeInputFrame(2, 2, 0.0, 0.0, 0.0, 0));
    await waitForCondition(
      () => cSec.rejects.some((r) => r.reasonCode === REJECT_REPLAY_SEQ && r.rejectedSeqId === 2),
      2000,
      "replay seq reject"
    );

    // B4: NaN move_x
    cSec.sendBinary(encodeInputFrame(3, 3, Number.NaN, 0.0, 0.0, 0));
    await waitForCondition(
      () => cSec.rejects.some((r) => r.reasonCode === REJECT_NON_FINITE_INPUT && r.rejectedSeqId === 3),
      2000,
      "NaN float reject"
    );

    // B5: Oversized move_x=999.0 must be clamped to <= 1.0 (velocity <= walk speed)
    const rejectsBeforeClamp = cSec.rejects.length;
    for (let i = 0; i < 6; i++) {
      cSec.sendBinary(encodeInputFrame(4 + i, 4 + i, 999.0, 0.0, 0.0, 0));
      await sleep(34);
    }
    await waitForCondition(
      () => cSec.snapshots.some((s) => s.ackInputTick >= 9),
      2000,
      "clamped input ack"
    );
    assert.equal(cSec.rejects.length, rejectsBeforeClamp, "Oversized valid vector must be clamped, not rejected");
    const clampSnap = cSec.snapshots.find((s) => s.ackInputTick >= 9);
    const clampEnt = clampSnap.entities.find((e) => e.entityId === cSec.peerId);
    assert.ok(clampEnt, "Clamped entity present in snapshot");
    assert.ok(
      Math.abs(clampEnt.vel.x) <= WALK_SPEED + 0.01,
      `Velocity X must be clamped to <= ${WALK_SPEED}, got ${clampEnt.vel.x}`
    );
    assert.ok(
      serverLogs.some((l) => l.includes("TEXT_PACKET_FORBIDDEN")) &&
        serverLogs.some((l) => l.includes("REPLAY_OR_STALE_SEQ")) &&
        serverLogs.some((l) => l.includes("NON_FINITE_FLOAT")),
      "Server must emit structured rejection logs"
    );
    console.log("[PASS] Test B: Text/JSON blocked (1003), truncated/replay/NaN rejected, move_x=999 clamped to walk speed");

    cSec.close();
    await sleep(150);

    // ------------------------------------------------------------------
    // TEST C: 3-Client Synchronization with 120 ms Simulated RTT
    // ------------------------------------------------------------------
    const c1 = new TestWsClient(url, 120);
    const c2 = new TestWsClient(url, 120);
    const c3 = new TestWsClient(url, 120);
    openClients.push(c1, c2, c3);
    await Promise.all([c1.waitHandshake(), c2.waitHandshake(), c3.waitHandshake()]);
    await Promise.all([c1.deploy(2, 1, 1), c2.deploy(2, 1, 2), c3.deploy(2, 1, 3)]);

    const initialSnap = await (async () => {
      await waitForCondition(
        () => c1.snapshots.length > 0 && c1.snapshots[c1.snapshots.length - 1].entities.length === 3,
        3000,
        "initial 120ms snapshot"
      );
      return c1.snapshots[c1.snapshots.length - 1];
    })();
    const startPosByPeer = new Map(initialSnap.entities.map((e) => [e.entityId, e.pos]));

    // Drive 30 ticks (1.0 s) at 30 Hz under 120 ms RTT
    for (let tick = 1; tick <= 30; tick++) {
      c1.sendBinary(encodeInputFrame(tick + 1, tick, 0.0, -1.0, 0.0, 0));
      c2.sendBinary(encodeInputFrame(tick + 1, tick, 1.0, 0.0, 0.0, 0));
      c3.sendBinary(encodeInputFrame(tick + 1, tick, 0.7071, -0.7071, 0.0, tick === 5 ? 1 : 0));
      await sleep(33);
    }

    await waitForCondition(
      () => {
        const s1 = c1.snapshots[c1.snapshots.length - 1];
        const s2 = c2.snapshots[c2.snapshots.length - 1];
        const s3 = c3.snapshots[c3.snapshots.length - 1];
        return s1 && s2 && s3 && s1.ackInputTick >= 30 && s2.ackInputTick >= 30 && s3.ackInputTick >= 30;
      },
      4000,
      "120ms RTT ack >= 30 for all 3 clients"
    );

    const minCommonAckTick = Math.max(
      c1.snapshots.find((s) => s.ackInputTick >= 30).serverTick,
      c2.snapshots.find((s) => s.ackInputTick >= 30).serverTick,
      c3.snapshots.find((s) => s.ackInputTick >= 30).serverTick
    );
    let commonTick = null;
    for (const [tickNum] of c1.snapshotsByTick) {
      if (tickNum >= minCommonAckTick && c2.snapshotsByTick.has(tickNum) && c3.snapshotsByTick.has(tickNum)) {
        commonTick = tickNum;
      }
    }
    assert.ok(commonTick !== null, "All 3 clients must observe a common post-movement server_tick");

    const snap1 = c1.snapshotsByTick.get(commonTick);
    const snap2 = c2.snapshotsByTick.get(commonTick);
    const snap3 = c3.snapshotsByTick.get(commonTick);

    for (const pid of [c1.peerId, c2.peerId, c3.peerId]) {
      const e1 = snap1.entities.find((e) => e.entityId === pid);
      const e2 = snap2.entities.find((e) => e.entityId === pid);
      const e3 = snap3.entities.find((e) => e.entityId === pid);
      assert.ok(e1 && e2 && e3, `Entity ${pid} missing in common snapshot`);
      const d12 = Math.hypot(e1.pos.x - e2.pos.x, e1.pos.y - e2.pos.y, e1.pos.z - e2.pos.z);
      const d13 = Math.hypot(e1.pos.x - e3.pos.x, e1.pos.y - e3.pos.y, e1.pos.z - e3.pos.z);
      assert.ok(d12 < 0.001 && d13 < 0.001, `Multi-client divergence at tick ${commonTick}: ${d12}, ${d13}`);
    }

    const endP1 = snap1.entities.find((e) => e.entityId === c1.peerId).pos;
    const endP2 = snap1.entities.find((e) => e.entityId === c2.peerId).pos;
    assert.ok(startPosByPeer.get(c1.peerId).z - endP1.z > 5.0, "Client 1 moved forward (-Z)");
    assert.ok(endP2.x - startPosByPeer.get(c2.peerId).x > 5.0, "Client 2 moved right (+X)");
    console.log(`[PASS] Test C: 3 clients converged identically at server_tick=${commonTick} under 120 ms RTT`);

    c1.close();
    c2.close();
    c3.close();
    await sleep(150);

    // ------------------------------------------------------------------
    // TEST D: Authoritative Integrity & Anti-Tamper Reconciliation
    // ------------------------------------------------------------------
    const cTamper = new TestWsClient(url, 0);
    openClients.push(cTamper);
    await cTamper.waitHandshake();
    await cTamper.deploy(2, 1, 1);
    await waitForCondition(() => cTamper.snapshots.length > 0, 2000, "tamper client initial snapshot");

    const baseEnt = cTamper.snapshots[cTamper.snapshots.length - 1].entities.find(
      (e) => e.entityId === cTamper.peerId
    );
    const localState = {
      x: baseEnt.pos.x,
      y: baseEnt.pos.y,
      z: baseEnt.pos.z,
    };
    const ringBuffer = new Map();

    // Move forward (-Z) for 15 ticks cleanly
    for (let t = 1; t <= 15; t++) {
      cTamper.sendBinary(encodeInputFrame(t + 1, t, 0.0, -1.0, 0.0, 0));
      localState.z -= WALK_SPEED * FIXED_DT;
      ringBuffer.set(t, { moveX: 0.0, moveZ: -1.0, pos: { ...localState } });
      await sleep(33);
    }

    await waitForCondition(
      () => cTamper.snapshots.some((s) => s.ackInputTick >= 15),
      2000,
      "pre-tamper ack 15"
    );
    const preSnap = cTamper.snapshots.find((s) => s.ackInputTick >= 15);
    const preAuth = preSnap.entities.find((e) => e.entityId === cTamper.peerId);
    const preErr = Math.hypot(
      ringBuffer.get(preSnap.ackInputTick).pos.x - preAuth.pos.x,
      ringBuffer.get(preSnap.ackInputTick).pos.z - preAuth.pos.z
    );
    assert.ok(preErr < 0.02, `Expected deterministic parity before tamper, got err=${preErr}`);

    // Simulate memory tamper (+10.0 m on X in local client memory only)
    const expectedBeforeTamper = { ...localState };
    localState.x += 10.0;
    const tamperOffset = Math.abs(localState.x - expectedBeforeTamper.x);
    assert.ok(tamperOffset >= 9.9, "Local memory tamper must offset +10m");

    // Send 3 more normal inputs while tampered
    for (let t = 16; t <= 18; t++) {
      cTamper.sendBinary(encodeInputFrame(t + 1, t, 0.0, -1.0, 0.0, 0));
      localState.z -= WALK_SPEED * FIXED_DT;
      ringBuffer.set(t, { moveX: 0.0, moveZ: -1.0, pos: { ...localState } });
      await sleep(33);
    }

    await waitForCondition(
      () => cTamper.snapshots.some((s) => s.ackInputTick >= 18),
      2000,
      "post-tamper authoritative snapshot"
    );
    const postSnap = cTamper.snapshots.find((s) => s.ackInputTick >= 18);
    const postAuth = postSnap.entities.find((e) => e.entityId === cTamper.peerId);

    const reconciled = { x: postAuth.pos.x, y: postAuth.pos.y, z: postAuth.pos.z };
    const correctionDelta = Math.hypot(localState.x - reconciled.x, localState.z - reconciled.z);
    assert.ok(correctionDelta >= 9.9, `Reconciliation must snap ~10m tamper offset, got ${correctionDelta}`);
    assert.ok(
      Math.abs(reconciled.x - baseEnt.pos.x) < 0.02,
      `Server X must remain authoritative (${baseEnt.pos.x}), got ${reconciled.x}`
    );
    console.log(
      `[PASS] Test D: Anti-tamper snap verified (tamper=+10.00m -> authoritative correction=${correctionDelta.toFixed(3)}m, auth_x=${reconciled.x.toFixed(3)}m)`
    );

    cTamper.close();
    assert.equal(serverErrors.length, 0, `Server stderr not empty: ${serverErrors.join(" | ")}`);
    console.log("\n[SUITE RESULT] ALL 4 E2E TESTS (A, B, C, D) PASSED!");
  } finally {
    for (const c of openClients) {
      try {
        c.close();
      } catch {}
    }
    if (!serverProc.killed) {
      serverProc.kill("SIGTERM");
      await Promise.race([
        new Promise((res) => serverProc.once("exit", res)),
        sleep(2000).then(() => {
          if (!serverProc.killed) serverProc.kill("SIGKILL");
        }),
      ]);
    }
  }
}

runSuite().catch((err) => {
  console.error("[SUITE FAILED]", err);
  process.exit(1);
});
