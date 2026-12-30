// A live single-scheduler VM. Commands run serially and never enter guest mailboxes.
import { spawn } from "node:child_process";
import { createInterface } from "node:readline";
import { resolve } from "node:path";

type Actor = { pid: string; queued: number; inbox: number };


type State = {
  elapsedNs: bigint;
  turns: number;
  runnable: number;
  live: number;
  entries: number;
  messageTimers: number;
  nextNs: bigint | null;
  actors: Actor[];
};

export async function startSession(args: string[], timeoutMs = 30_000) {
  if (!args.includes("--virtual-time") || args.includes("--") || args.includes("--damage")) {
    throw Error("Supply a virtual-time module invocation");
  }

  const vm = resolve(process.env.VM ?? "./vm-cli");
  const proc = spawn(vm, ["--interactive", ...args], { timeout: timeoutMs, killSignal: "SIGKILL" });
  const lines = createInterface({ input: proc.stderr })[Symbol.asyncIterator]();
  const output: Buffer[] = [];
  const errors: string[] = [];
  const closed = new Promise<number | null>(done => proc.on("close", code => done(code)));
  let ended = false;
  let busy = false;
  let state: State;

  proc.stdout.on("data", chunk => output.push(chunk));
  proc.on("error", error => errors.push(error.message));
  proc.stdin.on("error", error => errors.push(error.message));

  async function request(command?: string) {
    if (ended || busy) throw Error(ended ? "session ended" : "await the current command");

    busy = true;

    try {
      if (command) proc.stdin.write(command + "\n");

      const actors: Actor[] = [];

      while (true) {
        const next = await lines.next();

        if (next.done) {
          ended = true;
          const code = await closed;

          if (code !== 0) throw Error("VM exit " + code + " " + errors.join("\n") + Buffer.concat(output).toString());

          return null;
        }

        const row = next.value.split(" ");

        if (row[0] === "sim" && row[1] === "actor") {
          actors.push({ pid: row[2], queued: Number(row[3]), inbox: Number(row[4]) });
        } else if (row[0] === "sim" && row[1] === "state") {
          state = {
            elapsedNs: BigInt(row[2]), turns: Number(row[3]), runnable: Number(row[4]),
            live: Number(row[5]), entries: Number(row[6]), messageTimers: Number(row[7]),
            nextNs: row[8] === "-1" ? null : BigInt(row[8]), actors,
          };

          return state;
        } else errors.push(next.value);
      }
    } finally {
      busy = false;
    }
  }

  if (!await request()) throw Error("VM exited before the first turn");

  return {
    step: () => request("step"),
    runUntilIdle: () => request("idle"),
    advance(ms: number) {
      if (!Number.isSafeInteger(ms) || ms < 0) throw Error("expected nonnegative integer milliseconds");

      return request("advance " + ms);
    },
    kill(pid: string) {
      if (!state.actors.some(actor => actor.pid === pid)) throw Error("unknown actor");

      return request("kill " + pid);
    },
    processes: () => state.actors.map(actor => actor.pid),
    mailboxes: () => state.actors.map(actor => ({ ...actor })),
    pendingTimers: () => ({ entries: state.entries, messages: state.messageTimers, nextNs: state.nextNs }),
    inspect: () => request("inspect"),
    finish: () => request("auto"),
    output: () => Buffer.concat(output).toString(),
    close: async () => { if (!ended) await request("quit"); },
  };
}
