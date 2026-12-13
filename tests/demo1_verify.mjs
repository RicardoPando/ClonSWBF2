#!/usr/bin/env node
/**
 * Automated E2E Verification Suite for Etapa 1 (Playable Vertical Slice: Trooper Core)
 *  Test A: Data catalog (.tres) + 8-bit ID deploy contracts (valid + rejected IDs)
 *  Test B: Authoritative resource blocking (sprint drain, roll cooldown/capsule,
 *          jetpack gating/drain/cutoff, ammo depletion + authoritative reload)
 *  Test C: 1st/3rd person crosshair convergence + cull_mask (headless Godot scene)
 *  Test D: Etapa 0 regression suite (30 Hz, binary perimeter, 120 ms, anti-tamper)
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
const PKT_VITAL_DELTA = 0x07;

const REJECT_INVALID_DEPLOY = 6;

const BTN_JUMP = 0x01;
const BTN_SPRINT = 0x02;
const BTN_ROLL = 0x04;
const BTN_FIRE = 0x08;
const BTN_RELOAD = 0x10;

const MOBILITY_ROLL = 2;
const MOBILITY_JETPACK = 3;
const STATE_FLAG_COLLIDER_REDUCED = 0x02;

const MASK_HP = 0x01;
const MASK_MAX_HP = 0x02;
const MASK_AMMO_IN_MAG = 0x04;
const MASK_AMMO_RESERVE = 0x08;
const MASK_STAMINA = 0x10;
const MASK_MAX_STAMINA = 0x20;
const MASK_ROLL_COOLDOWN = 0x40;
const MASK_FLAGS = 0x80;

const FLAG_RELOADING = 0x01;
const FLAG_STAMINA_EXHAUSTED = 0x02;
const FLAG_ACTION_BLOCKED = 0x04;

const TEST_PORT = 19096;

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

function decodeVitalDelta(buf, seqId) {
  const mask = buf.readUInt8(8);
  let off = 9;
  const out = { type: PKT_VITAL_DELTA, seqId, mask };
  if (mask & MASK_HP) { out.hp = buf.readFloatLE(off); off += 4; }
  if (mask & MASK_MAX_HP) { out.maxHp = buf.readFloatLE(off); off += 4; }
  if (mask & MASK_AMMO_IN_MAG) { out.ammoMag = buf.readUInt16LE(off); off += 2; }
  if (mask & MASK_AMMO_RESERVE) { out.ammoRes = buf.readUInt16LE(off); off += 2; }
  if (mask & MASK_STAMINA) { out.stamina = buf.readFloatLE(off); off += 4; }
  if (mask & MASK_MAX_STAMINA) { out.maxStamina = buf.readFloatLE(off); off += 4; }
  if (mask & MASK_ROLL_COOLDOWN) { out.rollCd = buf.readFloatLE(off); off += 4; }
  if (mask & MASK_FLAGS) { out.flags = buf.readUInt8(off); off += 1; }
  assert.equal(off, buf.length, "Vital delta length mismatch");
  return out;
}

function decodePacket(arrayBuffer) {
  const buf = Buffer.from(arrayBuffer);
  assert.ok(buf.length >= 8, `Packet too short: ${buf.length}`);
  assert.equal(buf.readUInt16LE(0), MAGIC, "Invalid magic");
  assert.equal(buf.readUInt8(2), PROTOCOL_VER, "Invalid protocol version");
  const type = buf.readUInt8(3);
  const seqId = buf.readUInt32LE(4);

  if (type === PKT_HANDSHAKE_ASSIGN) {
    assert.equal(buf.length, 17);
    return { type, seqId, peerId: buf.readUInt32LE(8), serverTick: buf.readUInt32LE(12), tickRateHz: buf.readUInt8(16) };
  }
  if (type === PKT_DEPLOY_CONFIRM) {
    assert.equal(buf.length, 27);
    return {
      type, seqId, peerId: buf.readUInt32LE(8),
      factionId: buf.readUInt8(12), classId: buf.readUInt8(13), weaponId: buf.readUInt8(14),
      spawnPos: { x: buf.readFloatLE(15), y: buf.readFloatLE(19), z: buf.readFloatLE(23) },
    };
  }
  if (type === PKT_WORLD_SNAPSHOT) {
    assert.ok(buf.length >= 18);
    const serverTick = buf.readUInt32LE(8);
    const ackInputTick = buf.readUInt32LE(12);
    const entityCount = buf.readUInt16LE(16);
    assert.equal(buf.length, 18 + entityCount * 53, "Snapshot byte length mismatch");
    const entities = [];
    let offset = 18;
    for (let i = 0; i < entityCount; i++) {
      entities.push({
        entityId: buf.readUInt32LE(offset),
        pos: { x: buf.readFloatLE(offset + 4), y: buf.readFloatLE(offset + 8), z: buf.readFloatLE(offset + 12) },
        vel: { x: buf.readFloatLE(offset + 16), y: buf.readFloatLE(offset + 20), z: buf.readFloatLE(offset + 24) },
        yaw: buf.readFloatLE(offset + 28),
        pitch: buf.readFloatLE(offset + 32),
        factionId: buf.readUInt8(offset + 36),
        classId: buf.readUInt8(offset + 37),
        mobilityState: buf.readUInt8(offset + 38),
        stateFlags: buf.readUInt8(offset + 39),
        animStateId: buf.readUInt8(offset + 40),
        aimHitPos: { x: buf.readFloatLE(offset + 41), y: buf.readFloatLE(offset + 45), z: buf.readFloatLE(offset + 49) },
      });
      offset += 53;
    }
    return { type, seqId, serverTick, ackInputTick, entities };
  }
  if (type === PKT_SERVER_REJECT) {
    assert.equal(buf.length, 13);
    return { type, seqId, reasonCode: buf.readUInt8(8), rejectedSeqId: buf.readUInt32LE(9) };
  }
  if (type === PKT_VITAL_DELTA) {
    return decodeVitalDelta(buf, seqId);
  }
  throw new Error(`Unexpected packet type: 0x${type.toString(16)}`);
}

class TestWsClient {
  constructor(url) {
    this.url = url;
    this.ws = new WebSocket(url);
    this.ws.binaryType = "arraybuffer";
    this.peerId = 0;
    this.nextSeq = 1;
    this.nextTick = 1;
    this.deployConfirm = null;
    this.snapshots = [];
    this.rejects = [];
    this.vitals = {};
    this.flagsSeen = [];
    this.maxY = -Infinity;
    this.mobilitySeen = new Set();
    this.reducedColliderSeen = false;
    this.rollCooldownSeen = 0;
    this.closedEvent = null;
    this._handshakePromise = new Promise((resolve, reject) => {
      this._resolveHandshake = resolve;
      this._rejectHandshake = reject;
    });

    this.ws.addEventListener("message", (ev) => {
      if (typeof ev.data === "string") {
        throw new Error("Received unexpected text frame from server");
      }
      this._handleDecoded(Buffer.from(ev.data));
    });
    this.ws.addEventListener("close", (ev) => {
      this.closedEvent = { code: ev.code, reason: ev.reason };
    });
    this.ws.addEventListener("error", (err) => {
      if (this.peerId === 0) this._rejectHandshake(err);
    });
  }

  _handleDecoded(buf) {
    const pkt = decodePacket(buf);
    if (pkt.type === PKT_HANDSHAKE_ASSIGN) {
      this.peerId = pkt.peerId;
      this._resolveHandshake(pkt);
    } else if (pkt.type === PKT_DEPLOY_CONFIRM) {
      this.deployConfirm = pkt;
    } else if (pkt.type === PKT_WORLD_SNAPSHOT) {
      this.snapshots.push(pkt);
      if (this.snapshots.length > 600) this.snapshots.shift();
      const own = pkt.entities.find((e) => e.entityId === this.peerId);
      if (own) {
        this.maxY = Math.max(this.maxY, own.pos.y);
        this.mobilitySeen.add(own.mobilityState);
        if ((own.stateFlags & STATE_FLAG_COLLIDER_REDUCED) !== 0) this.reducedColliderSeen = true;
      }
    } else if (pkt.type === PKT_VITAL_DELTA) {
      if (pkt.hp !== undefined) this.vitals.hp = pkt.hp;
      if (pkt.maxHp !== undefined) this.vitals.maxHp = pkt.maxHp;
      if (pkt.ammoMag !== undefined) this.vitals.ammoMag = pkt.ammoMag;
      if (pkt.ammoRes !== undefined) this.vitals.ammoRes = pkt.ammoRes;
      if (pkt.stamina !== undefined) this.vitals.stamina = pkt.stamina;
      if (pkt.maxStamina !== undefined) this.vitals.maxStamina = pkt.maxStamina;
      if (pkt.rollCd !== undefined) {
        this.vitals.rollCd = pkt.rollCd;
        this.rollCooldownSeen = Math.max(this.rollCooldownSeen, pkt.rollCd);
      }
      if (pkt.flags !== undefined) {
        this.vitals.flags = pkt.flags;
        this.flagsSeen.push(pkt.flags);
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

  sendDeploy(factionId, classId, spawnPointId) {
    this.sendBinary(encodeDeployRequest(this.nextSeq++, factionId, classId, spawnPointId));
  }

  async deploy(factionId, classId, spawnPointId, timeoutMs = 4000) {
    this.sendDeploy(factionId, classId, spawnPointId);
    await waitForCondition(() => this.deployConfirm !== null, timeoutMs, "deploy confirm");
    return this.deployConfirm;
  }

  sendInput(moveX, moveZ, yaw, buttons, pitch = 0.0, aim = [0, 0, -1]) {
    this.sendBinary(encodeInputFrame(this.nextSeq++, this.nextTick++, moveX, moveZ, yaw, buttons, pitch, aim));
  }

  ownEntity() {
    if (this.snapshots.length === 0) return null;
    const snap = this.snapshots[this.snapshots.length - 1];
    return snap.entities.find((e) => e.entityId === this.peerId) || null;
  }

  ownSpeed2D() {
    const ent = this.ownEntity();
    if (!ent) return 0;
    return Math.hypot(ent.vel.x, ent.vel.z);
  }

  sendBinary(buf) {
    if (this.ws.readyState === WebSocket.OPEN) this.ws.send(buf);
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

/** Drives input frames at ~30 Hz for the given number of ticks. */
async function driveTicks(client, ticks, fn) {
  for (let i = 0; i < ticks; i++) {
    fn(i);
    await sleep(33);
  }
}

async function runSuite() {
  const serverLogs = [];
  const serverErrors = [];
  const openClients = [];
  const url = `ws://127.0.0.1:${TEST_PORT}`;

  console.log(`[SUITE D1] Starting Godot --headless server on port ${TEST_PORT}...`);
  const serverProc = spawn(
    "godot",
    ["--headless", "--path", GODOT_PROJECT_DIR, "--", "--server", "--host=127.0.0.1", `--port=${TEST_PORT}`],
    { stdio: ["ignore", "pipe", "pipe"] }
  );
  serverProc.stdout.on("data", (chunk) => {
    for (const line of chunk.toString("utf8").split(/\r?\n/)) {
      if (line.trim()) serverLogs.push(line);
    }
  });
  serverProc.stderr.on("data", (chunk) => {
    for (const line of chunk.toString("utf8").split(/\r?\n/)) {
      if (line.trim()) serverErrors.push(line);
    }
  });

  try {
    await waitForCondition(
      () => serverLogs.some((l) => l.includes("AuthoritativeSimulationLoop listening")),
      8000,
      "server startup log"
    );
    assert.equal(serverErrors.length, 0, `Unexpected server stderr: ${serverErrors.join(" | ")}`);

    // ------------------------------------------------------------------
    // TEST A: .tres data catalog + 8-bit ID deploy contracts
    // ------------------------------------------------------------------
    const cA = new TestWsClient(url);
    openClients.push(cA);
    await cA.waitHandshake();

    // Invalid faction_id = 99 must be rejected
    cA.sendDeploy(99, 1, 1);
    await waitForCondition(
      () => cA.rejects.some((r) => r.reasonCode === REJECT_INVALID_DEPLOY),
      3000,
      "reject faction_id=99"
    );
    // Invalid class_id = 0 must be rejected
    const rejBefore = cA.rejects.length;
    cA.sendDeploy(1, 0, 1);
    await waitForCondition(() => cA.rejects.length > rejBefore, 3000, "reject class_id=0");
    // Invalid spawn_point_id = 99 must be rejected
    const rejBefore2 = cA.rejects.length;
    cA.sendDeploy(1, 1, 99);
    await waitForCondition(() => cA.rejects.length > rejBefore2, 3000, "reject spawn_point_id=99");

    // Valid deploy: faction 1 (Maquinas, hp x1.15) + class 1 (trooper, plasma rifle)
    const conf = await cA.deploy(1, 1, 1);
    assert.equal(conf.factionId, 1);
    assert.equal(conf.classId, 1);
    assert.equal(conf.weaponId, 1, "Trooper primary weapon must be plasma_rifle (id=1)");
    assert.ok(Math.abs(conf.spawnPos.x - -24.0) < 0.01 && Math.abs(conf.spawnPos.z) < 0.01,
      `Faction 1 Spawn Alpha must be (-24, 0.9, 0), got ${JSON.stringify(conf.spawnPos)}`);

    // First vital delta must reflect .tres stats exactly: hp=100*1.15, ammo=30/180, stamina=100
    await waitForCondition(
      () => cA.vitals.hp !== undefined && cA.vitals.ammoMag !== undefined && cA.vitals.stamina !== undefined,
      3000,
      "initial vital delta"
    );
    assert.ok(Math.abs(cA.vitals.hp - 115.0) < 0.01, `hp must be 115 (100*1.15), got ${cA.vitals.hp}`);
    assert.ok(Math.abs(cA.vitals.maxHp - 115.0) < 0.01, `max_hp must be 115, got ${cA.vitals.maxHp}`);
    assert.equal(cA.vitals.ammoMag, 30, "plasma rifle magazine_size=30 from .tres");
    assert.equal(cA.vitals.ammoRes, 180, "plasma rifle reserve_ammo_max=180 from .tres");
    assert.ok(Math.abs(cA.vitals.stamina - 100.0) < 0.01, `stamina must be 100 (100*1.0), got ${cA.vitals.stamina}`);
    cA.close();

    // Second profile: faction 2 (Liberacion) + class 3 (recon): hp=80, stamina=110*1.1=121
    const cA2 = new TestWsClient(url);
    openClients.push(cA2);
    await cA2.waitHandshake();
    const conf2 = await cA2.deploy(2, 3, 2);
    assert.equal(conf2.weaponId, 1);
    await waitForCondition(() => cA2.vitals.hp !== undefined && cA2.vitals.stamina !== undefined, 3000, "recon vitals");
    assert.ok(Math.abs(cA2.vitals.hp - 80.0) < 0.01, `recon hp must be 80, got ${cA2.vitals.hp}`);
    assert.ok(Math.abs(cA2.vitals.stamina - 121.0) < 0.05, `recon stamina must be 121 (110*1.1), got ${cA2.vitals.stamina}`);
    cA2.close();
    await sleep(150);
    console.log("[PASS] Test A: .tres catalog + u8 deploy (valid IDs confirmed, faction=99/class=0/spawn=99 rejected, vitals match .tres)");

    // ------------------------------------------------------------------
    // TEST B1: Sprint drains stamina -> server forces walk speed
    // ------------------------------------------------------------------
    const cS = new TestWsClient(url);
    openClients.push(cS);
    await cS.waitHandshake();
    await cS.deploy(1, 1, 2); // trooper fid1 sp2 (-24,-12): clear diagonal lane to (18,30)
    await waitForCondition(() => cS.vitals.stamina !== undefined, 3000, "sprint vitals init");

    let sprintSpeedSeen = 0;
    let postExhaustSpeed = -1;
    const sprintDriver = driveTicks(cS, 170, () => {
      cS.sendInput(0.7071, 0.7071, 0.0, BTN_SPRINT);
      const sp = cS.ownSpeed2D();
      const exhausted = cS.flagsSeen.some((f) => (f & FLAG_STAMINA_EXHAUSTED) !== 0);
      if (!exhausted && sp > sprintSpeedSeen) sprintSpeedSeen = sp;
      if (exhausted && postExhaustSpeed < 0 && sp > 0.1) postExhaustSpeed = sp;
    });
    try {
      await waitForCondition(
        () => cS.flagsSeen.some((f) => (f & FLAG_STAMINA_EXHAUSTED) !== 0) && postExhaustSpeed >= 0,
        8000,
        "stamina exhausted flag while sprinting"
      );
    } catch (e) {
      console.error("[DEBUG] vitals=", JSON.stringify(cS.vitals), "flagsSeen=", cS.flagsSeen.slice(-12), "speed=", cS.ownSpeed2D(), "snaps=", cS.snapshots.length, "deployed=", !!cS.deployConfirm);
      throw e;
    }
    await sprintDriver;
    assert.ok(sprintSpeedSeen > 8.5, `Sprint speed must reach ~9.0 m/s, got ${sprintSpeedSeen}`);
    assert.ok(
      postExhaustSpeed > 4.5 && postExhaustSpeed < 6.6,
      `After exhaustion server must force walk speed ~5.7 m/s, got ${postExhaustSpeed}`
    );
    assert.ok(cS.vitals.stamina <= 0.5, `Stamina must be ~0 after drain, got ${cS.vitals.stamina}`);
    cS.close();
    console.log(`[PASS] Test B1: sprint drained stamina to 0 and server forced walk speed (sprint=${sprintSpeedSeen.toFixed(2)} -> walk=${postExhaustSpeed.toFixed(2)} m/s)`);
    await sleep(150);

    // ------------------------------------------------------------------
    // TEST B2: Tactical roll (capsule 0.9 m, impulse, 1.5 s cooldown block)
    // ------------------------------------------------------------------
    const cR = new TestWsClient(url);
    openClients.push(cR);
    await cR.waitHandshake();
    await cR.deploy(1, 1, 1);
    await waitForCondition(() => cR.vitals.stamina !== undefined, 3000, "roll vitals init");
    const staminaBeforeRoll = cR.vitals.stamina;

    // Single roll pulse (edge-triggered) with forward movement
    await driveTicks(cR, 1, () => cR.sendInput(0.0, 1.0, 0.0, BTN_ROLL));
    await waitForCondition(
      () => cR.mobilitySeen.has(MOBILITY_ROLL),
      2000,
      "mobility_state=ROLL"
    );
    // Keep hammering BTN_ROLL during the 1.5 s cooldown: must NOT roll again
    const rollCountWindowStart = Date.now();
    let rollTicksDuringCooldown = 0;
    await driveTicks(cR, 40, (i) => {
      // Discrete re-presses (2 ticks held, 2 released) to force edge-triggered denials
      const pressed = (i % 4) < 2;
      cR.sendInput(0.0, 1.0, 0.0, pressed ? BTN_ROLL : 0);
      const ent = cR.ownEntity();
      if (ent && ent.mobilityState === MOBILITY_ROLL && Date.now() - rollCountWindowStart > 700) {
        rollTicksDuringCooldown++;
      }
    });
    assert.ok(cR.reducedColliderSeen, "Snapshot must report reduced capsule (0.9 m) during roll");
    assert.ok(cR.rollCooldownSeen > 0.9, `Roll cooldown ~1.5 s must be reported, got ${cR.rollCooldownSeen}`);
    assert.ok(
      cR.vitals.stamina < staminaBeforeRoll - 15.0,
      `Roll must consume ~20 stamina (before=${staminaBeforeRoll}, after=${cR.vitals.stamina})`
    );
    assert.equal(rollTicksDuringCooldown, 0, "No second roll allowed during the 1.5 s cooldown");
    assert.ok(
      cR.flagsSeen.some((f) => (f & FLAG_ACTION_BLOCKED) !== 0),
      "Server must flag action_blocked_by_server when roll is denied"
    );
    cR.close();
    console.log("[PASS] Test B2: roll consumed stamina, reduced capsule to 0.9 m, cooldown 1.5 s blocked re-roll (action_blocked flagged)");
    await sleep(150);

    // ------------------------------------------------------------------
    // TEST B3: Jetpack (trooper has_jetpack=true) drains and cuts at 0
    // ------------------------------------------------------------------
    const cJ = new TestWsClient(url);
    openClients.push(cJ);
    await cJ.waitHandshake();
    await cJ.deploy(1, 1, 2);
    await waitForCondition(() => cJ.vitals.stamina !== undefined, 3000, "jetpack vitals init");

    cJ.sendInput(0, 0, 0, BTN_JUMP); // ground jump
    await sleep(120);
    // Hold jump ONLY until the server reports stamina exhaustion, then release.
    let exhaustedSeen = false;
    await driveTicks(cJ, 300, () => {
      exhaustedSeen = exhaustedSeen || cJ.flagsSeen.some((f) => (f & FLAG_STAMINA_EXHAUSTED) !== 0);
      cJ.sendInput(0, 0, 0, exhaustedSeen ? 0 : BTN_JUMP);
    });
    await waitForCondition(() => cJ.mobilitySeen.has(MOBILITY_JETPACK), 1000, "mobility_state=JETPACK");
    assert.ok(exhaustedSeen, "Jetpack must drain stamina to exhaustion");
    assert.ok(cJ.maxY > 3.0, `Jetpack must lift player above 3.0 m, max y=${cJ.maxY}`);
    const finalEnt = cJ.ownEntity();
    assert.ok(finalEnt && finalEnt.pos.y < 1.6, `After cutoff the player must land (y=${finalEnt ? finalEnt.pos.y : "n/a"})`);
    cJ.close();
    console.log(`[PASS] Test B3: jetpack climbed to ${cJ.maxY.toFixed(2)} m, drained stamina, thrust cut at 0 and player landed`);
    await sleep(150);

    // TEST B3b: heavy class (has_jetpack=false) must NEVER enter jetpack state
    const cH = new TestWsClient(url);
    openClients.push(cH);
    await cH.waitHandshake();
    await cH.deploy(1, 2, 1);
    await waitForCondition(() => cH.vitals.stamina !== undefined, 3000, "heavy vitals init");
    cH.sendInput(0, 0, 0, BTN_JUMP);
    await sleep(120);
    await driveTicks(cH, 60, () => cH.sendInput(0, 0, 0, BTN_JUMP));
    assert.ok(!cH.mobilitySeen.has(MOBILITY_JETPACK), "Heavy class must never enter JETPACK state");
    assert.ok(cH.maxY < 2.45, `Heavy jump apex must stay below 2.45 m, got ${cH.maxY}`);
    cH.close();
    console.log(`[PASS] Test B3b: class without jetpack denied (max apex=${cH.maxY.toFixed(2)} m, no JETPACK state)`);
    await sleep(150);

    // ------------------------------------------------------------------
    // TEST B4: Ammo depletion blocks fire; authoritative reload refills
    // ------------------------------------------------------------------
    const cF = new TestWsClient(url);
    openClients.push(cF);
    await cF.waitHandshake();
    await cF.deploy(1, 1, 1);
    await waitForCondition(() => cF.vitals.ammoMag === 30, 3000, "fire vitals init");

    // Hold FIRE: 30 rounds at 8 rps -> empty in ~3.75 s
    const fireDriver = driveTicks(cF, 170, () => cF.sendInput(0, 0, 0, BTN_FIRE, 0.0, [0, 0, -1]));
    await waitForCondition(() => cF.vitals.ammoMag === 0, 8000, "magazine emptied");
    await fireDriver;
    assert.ok(
      cF.flagsSeen.some((f) => (f & FLAG_ACTION_BLOCKED) !== 0),
      "Server must flag action_blocked when firing with an empty magazine"
    );
    assert.equal(cF.vitals.ammoMag, 0, "Magazine must stay at 0 while fire is held without reload");

    // Authoritative reload: pulse RELOAD, wait reload_time_sec=2.0 s
    await driveTicks(cF, 3, () => cF.sendInput(0, 0, 0, BTN_RELOAD));
    await waitForCondition(
      () => cF.flagsSeen.some((f) => (f & FLAG_RELOADING) !== 0),
      2000,
      "reloading flag"
    );
    await waitForCondition(() => cF.vitals.ammoMag === 30, 4000, "magazine refilled after reload");
    assert.equal(cF.vitals.ammoRes, 150, `Reserve must be 180-30=150 after reload, got ${cF.vitals.ammoRes}`);
    cF.close();
    console.log("[PASS] Test B4: continuous fire emptied the 30-round magazine (fire blocked at 0), reload refilled 30/150 after 2.0 s");

    // ------------------------------------------------------------------
    // TEST C: 1P/3P crosshair convergence + VisualInstance3D layer filtering
    // ------------------------------------------------------------------
    console.log("[SUITE D1] Running headless camera convergence scene test...");
    const camTest = spawn(
      "godot",
      ["--headless", "--path", GODOT_PROJECT_DIR, "--script", path.join(ROOT_DIR, "tests/headless/camera_convergence_check.gd")],
      { stdio: ["ignore", "pipe", "pipe"] }
    );
    let camOut = "";
    camTest.stdout.on("data", (d) => (camOut += d.toString("utf8")));
    camTest.stderr.on("data", (d) => (camOut += d.toString("utf8")));
    const camExit = await new Promise((res) => camTest.once("exit", res));
    assert.equal(camExit, 0, `Camera convergence test failed:\n${camOut}`);
    assert.ok(camOut.includes("ALL CAMERA CONVERGENCE CHECKS PASSED"), "Camera test must report success");
    console.log("[PASS] Test C: 1P/3P impacts converged (<0.05 m) at 10/25/45 m and layer-2 cull_mask filtering verified");

    // ------------------------------------------------------------------
    // TEST D: Etapa 0 regression (binary perimeter, 30 Hz, 120 ms, anti-tamper)
    // ------------------------------------------------------------------
    console.log("[SUITE D1] Running Etapa 0 regression suite (demo0_verify.mjs)...");
    const d0 = spawn("node", [path.join(ROOT_DIR, "tests/demo0_verify.mjs")], { stdio: ["ignore", "pipe", "pipe"] });
    let d0Out = "";
    d0.stdout.on("data", (d) => (d0Out += d.toString("utf8")));
    d0.stderr.on("data", (d) => (d0Out += d.toString("utf8")));
    const d0Exit = await new Promise((res) => d0.once("exit", res));
    assert.equal(d0Exit, 0, `Etapa 0 regression failed:\n${d0Out}`);
    assert.ok(d0Out.includes("ALL 4 E2E TESTS (A, B, C, D) PASSED"), "Demo0 suite must pass");
    console.log("[PASS] Test D: Etapa 0 regression suite passed (30 Hz, JSON/text rejected, NaN rejected, 120 ms RTT sync, anti-tamper snap)");

    assert.equal(serverErrors.length, 0, `Server stderr not empty: ${serverErrors.join(" | ")}`);
    console.log("\n[SUITE RESULT] ALL ETAPA 1 TESTS (A, B1-B4, C, D) PASSED!");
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

process.on("unhandledRejection", (e) => { console.error("[UNHANDLED]", e); });
