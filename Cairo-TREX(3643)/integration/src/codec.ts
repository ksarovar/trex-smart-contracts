/** Cairo calldata encoding / decoding helpers (felt252, u256, bool, ByteArray, arrays) without needing an ABI. */

const TWO_128 = 1n << 128n;

export const felt = (v: bigint | number | string): string => "0x" + BigInt(v).toString(16);
export const u256 = (v: bigint | number): string[] => [felt(BigInt(v) % TWO_128), felt(BigInt(v) / TWO_128)];
export const bool = (b: boolean): string[] => [b ? "0x1" : "0x0"];
export const array = (items: (string | bigint)[], enc: (x: never) => string[] = (x) => [felt(x as bigint)]): string[] => [
  felt(items.length),
  ...items.flatMap((i) => enc(i as never)),
];

/** Serialise bytes (or a UTF-8 string) as a Cairo ByteArray: full 31-byte words, pending word, pending length. */
export function byteArray(input: Uint8Array | string): string[] {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  const full = Math.floor(bytes.length / 31);
  const words: string[] = [];
  const toFelt = (b: Uint8Array) => felt(b.length ? BigInt("0x" + Buffer.from(b).toString("hex")) : 0n);
  for (let i = 0; i < full; i++) words.push(toFelt(bytes.slice(i * 31, i * 31 + 31)));
  const pending = bytes.slice(full * 31);
  return [felt(full), ...words, toFelt(pending), felt(pending.length)];
}

export const toU256 = (low: string, high: string): bigint => BigInt(low) + BigInt(high) * TWO_128;

/** Decode a ByteArray starting at index 0 of `felts`; returns the string. */
export function decodeByteArray(felts: string[]): string {
  const n = Number(BigInt(felts[0]));
  const parts: Buffer[] = [];
  const word = (f: string, len: number) => Buffer.from(BigInt(f).toString(16).padStart(len * 2, "0"), "hex");
  for (let i = 0; i < n; i++) parts.push(word(felts[1 + i], 31));
  const pendingLen = Number(BigInt(felts[2 + n]));
  if (pendingLen) parts.push(word(felts[1 + n], pendingLen));
  return Buffer.concat(parts).toString("utf8");
}

export const hex64 = (v: string | bigint) => "0x" + BigInt(v).toString(16).padStart(64, "0");
export const sameAddress = (a: string, b: string) => BigInt(a) === BigInt(b);
