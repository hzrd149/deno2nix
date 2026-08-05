import { encodeHex } from "@std/encoding/hex";
import kleur from "kleur";

kleur.enabled = false;
console.log(kleur.green(encodeHex(new TextEncoder().encode("deno2nix"))));
