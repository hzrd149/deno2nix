import { encodeHex } from "@std/encoding/hex";

const relativeFile = await Deno.readTextFile("runtime-input.txt");
const importedValue = encodeHex(new TextEncoder().encode("deno2nix"));

console.log(`${Deno.cwd()}:${relativeFile}:${importedValue}`);
