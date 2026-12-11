import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const context = vm.createContext({ now: () => new Date(2026, 0, 12, 12).getTime() });
const prototype = new URL("../../prototype/care-calendar.js", import.meta.url);
vm.runInContext(readFileSync(prototype, "utf8"), context);
const toTime = (date) => [date.getHours(), date.getMinutes()].map(n => String(n).padStart(2, "0")).join(":");
const events = context.sampleCalendarEvents();
const proposals = events.filter(row => row.category === "suggestion");
assert.equal(proposals.length, 1);
assert.equal(proposals[0].title, "Pack my changing bag");
assert.equal(proposals[0].at, context.now() + 45 * 60000);
const expected = events.filter(row => row.category !== "suggestion").map(({ at, end, id, sample, ...care }) => {
    const start = new Date(at);
    return { day: start.getDate() - 12, at: toTime(start), ...care, ...(end ? {end: toTime(new Date(end))} : {}) };
});
const fixture = new URL("../AgentBaby/sample-care-week.json", import.meta.url);
assert.deepEqual(JSON.parse(readFileSync(fixture, "utf8")), JSON.parse(JSON.stringify(expected)));
console.log(`All ${expected.length} native fixture rows match the prototype.`);
