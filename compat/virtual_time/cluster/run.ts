import assert from "node:assert/strict";
import { simulate, replay, shrink, type Scenario } from "../../../tools/network-simulation";

const scenario: Scenario = {
  senderEpoch: 1000, replicaEpoch: 2000, seed: 42,
  writes: [1, 2, 3, 4, 5, 6, 7, 8].map(id => ({ id, at: id * 10 })),
  required: 7,
  faults: [
    { kind: "delay", id: 1, ms: 15 },
    { kind: "delay", id: 3, ms: 30 },
    { kind: "restart", from: 35, until: 45 },
    { kind: "drop", id: 5 },
    { kind: "delay", id: 7, ms: 5 },
    { kind: "partition", from: 74, until: 78 },
  ],
};

const run = simulate(scenario);

assert.deepEqual(run.nodes[1].packets, [{ at: 25, id: 1 }, { at: 25, id: 2 }]);

assert.deepEqual(run.nodes[2].packets, [{ at: 15, id: 6 }, { at: 35, id: 8 }]);

assert.deepEqual(run.dropped.map(d => d.reason), ["restart", "restart", "drop", "partition"]);

assert.equal(run.failure, "missing write 7");

assert.equal(simulate({ ...scenario, faults: [] }).failure, null);

const minimal = shrink(run);

assert.deepEqual(minimal.scenario.faults, scenario.faults.slice(-2));

assert.deepEqual(minimal.scenario.writes, [{ id: 7, at: 70 }]);

const corrupted = structuredClone(minimal);

corrupted.nodes[1].decisions[0] += "1";

assert.throws(() => replay(corrupted));

if (process.argv[2]) await Bun.write(process.argv[2], JSON.stringify(minimal, null, 2));

process.stdout.write("Cluster replay passed. Eight writes and six faults reduced to one write, a delay and a partition. Corrupted trace rejected.\n");
