#!/usr/bin/env bun
import { $ } from "bun";
import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startSession } from "../../tools/beam-session";

const dir = await mkdtemp(join(tmpdir(), "beam-session-"));
const info = 'io:format("~s~n~s~n~s~n~s~n~s~n",[erlang:system_info(otp_release),erlang:system_info(version),code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().';
const [otp, version, ...libs] = (await $`erl +S 1 -noshell -eval ${info}`.text()).trim().split(/\r?\n/);
const args = ["--virtual-time","1","--otp",otp,version,...[dir,...libs].flatMap(d => ["-pa",d])];

async function manual() {
  const vm = await startSession([...args,"virtual_time","manual"]);

  try {
    assert.equal((await vm.step())?.turns, 1);

    const idle = await vm.runUntilIdle();

    assert.equal(idle?.runnable, 0);
    assert.equal(vm.pendingTimers().nextNs, 24_000_000n);
    assert.ok(vm.processes().length >= 2);

    const before = await vm.advance(24);

    assert.equal(before?.turns, idle?.turns);
    assert.equal(before?.elapsedNs, 24_000_000n);
    assert.equal(vm.pendingTimers().nextNs, 24_000_000n);
    assert.equal((await vm.runUntilIdle())?.nextNs, 25_000_000n);

    await vm.advance(1);

    assert.equal((await vm.runUntilIdle())?.nextNs, 30_000_000n);

    await vm.advance(75);

    assert.equal(await vm.runUntilIdle(), null);
    assert.match(vm.output(), /result 0/);
  } finally {
    await vm.close();
  }
}

async function crash() {
  const vm = await startSession([...args, "probe", "waiting"]);

  try {
    await vm.runUntilIdle();

    const child = vm.mailboxes().find(a => a.inbox === 2);

    assert.ok(child);

    const after = await vm.kill(child.pid);

    assert.ok(after && !vm.processes().includes(child.pid));
    assert.equal(after.elapsedNs, 0n);

    await vm.finish();

    assert.match(vm.output(), /result 0/);
  } finally {
    await vm.close();
  }
}

try {
  await $`erlc +deterministic -o ${dir} ${join(import.meta.dir,"virtual_time.erl")} ${join(import.meta.dir,"probe.erl")}`.quiet();

  await manual();
  await crash();

  const isolated = await startSession([...args, "probe", "effects"]);

  await isolated.finish();

  assert.match(isolated.output(), /result 0/);

  process.stdout.write("Interactive control passed. Advancing left the guest paused before timeout delivery.\n");
} finally {
  await rm(dir, { recursive: true, force: true });
}
