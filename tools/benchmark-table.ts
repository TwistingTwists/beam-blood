// Release timing files contain one line per round, suite and VM.
// Check the unrounded observations before producing any comparison.
const suites = {
  sequential:
    "fib tak reverse quicksort queens sieve floats tuples maps parse build closures catches",
  aot_time: "sum tree",
  block_probe: "json uri",
  concurrent:
    "spawn_one spawn_alive spawn_linked ping pairs ping_100_words ping_100_kb ping_binary ring crowd call call_behind search_behind patient timers",
};

function median(times: number[]) {
  const sorted = times.toSorted((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);

  return (sorted[mid] + sorted[sorted.length - 1 - mid]) / 2000;
}

export function benchmarkTable(raw: string) {
  const lines = raw.trim().split(/\r?\n/);
  const rounds = lines.length / (Object.keys(suites).length * 2);

  if (!Number.isInteger(rounds) || rounds < 6) throw Error("Need at least six complete rounds");
  const rows = new Map<string, { answer: string; otp: number[]; blood: number[] }>();

  for (let r = 0; r < rounds; r++) {
    for (const [suite, names] of Object.entries(suites)) {
      const order = r % 2 ? (["blood", "otp"] as const) : (["otp", "blood"] as const);

      for (const engine of order) {
        const prefix = [r, suite, engine].join(" ");
        const line = lines.shift() ?? "";

        if (!line.startsWith(prefix + " ")) throw Error("Expected " + prefix);
        const timings = line.slice(prefix.length + 1).split(" ");

        for (const name of names.split(" ")) {
          const match = timings.shift()?.match(/^\{(\w+),(\d+),(.+)\}$/);

          if (!match || match[1] !== name || Number(match[2]) === 0)
            throw Error("Invalid " + name + " in " + prefix);
          const row = rows.get(name) ?? { answer: match[3], otp: [], blood: [] };

          if (row.answer !== match[3]) throw Error("Answer mismatch for " + name);
          row[engine].push(Number(match[2]));
          rows.set(name, row);
        }

        if (timings.length) throw Error("Unexpected workload in " + prefix);
      }
    }
  }

  const result = [];

  for (const [label, group] of [
    ["Sequential", [...rows].slice(0, 17)],
    ["Concurrent", [...rows].slice(17)],
  ] as const) {
    const ratios = group.map(([, row]) => median(row.blood) / median(row.otp));
    const mean = Math.exp(ratios.reduce((sum, x) => sum + Math.log(x), 0) / group.length);
    result.push(
      "### " + label,
      "",
      "Blood was faster in " +
        ratios.filter((x) => x < 1).length +
        " of " +
        group.length +
        " workloads. The geometric mean of Blood time divided by OTP time was " +
        mean.toFixed(3) +
        "×.",
      "",
      "| Workload | OTP 29 JIT (ms) | Blood JIT (ms) | Blood / OTP |",
      "| --- | ---: | ---: | ---: |",
    );

    for (const [name, row] of group) {
      const otp = median(row.otp),
        blood = median(row.blood);

      result.push(
        "| " +
          name +
          " | " +
          otp.toFixed(3) +
          " | " +
          blood.toFixed(3) +
          " | " +
          (blood / otp).toFixed(3) +
          "× |",
      );
    }

    result.push("");
  }

  return result.join("\n").trimEnd();
}
