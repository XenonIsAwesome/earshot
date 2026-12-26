// Runs a program built for wasm32, which exports `main` and imports nothing, and times it from
// outside, as such a program has no clock of its own: node run.mjs program.wasm
import { readFile } from 'node:fs/promises';

const { instance } = await WebAssembly.instantiate(await readFile(process.argv[2]), {});
const start = process.hrtime.bigint();
instance.exports.main();
const nanos = process.hrtime.bigint() - start;
console.log(`pure Calx AES-128, 160-byte frames, as WebAssembly in V8: ${nanos / 20000n} ns each`);
