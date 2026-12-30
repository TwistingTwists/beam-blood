import { expect, test } from "bun:test";
import { benchmarkTable } from "./benchmark-table";

const results = await Bun.file(import.meta.dir + "/../changelog/benchmarks/0.1.0.txt").text();

test("0.1.0 has all 32 paired medians", () => {
  const table = benchmarkTable(results);
  expect(table.match(/^\| \w+ \| \d/gm)).toHaveLength(32);
  expect(table).toContain("| json | 8.125 | 9.405 |");
});

test("partial rounds, duplicate rows and changed answers fail", () => {
  expect(() => benchmarkTable(results.split("\n").slice(1).join("\n"))).toThrow();
  expect(() => benchmarkTable(results.replace("{tak,", "{fib,"))).toThrow();
  expect(() => benchmarkTable(results.replace(",196418}", ",0}"))).toThrow();
});
