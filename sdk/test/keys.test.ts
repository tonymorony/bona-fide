import { expect, test } from "vitest";
import { authorizationNonce, keyOf, repoIdOf, termsHash } from "../src/index.ts";

// Expected values come from Foundry's cast, not from this code:
//   cast keccak "github:codertocat/hello-world"
//   cast keccak $(cast abi-encode 'f(bytes32,uint8,uint64)' <repoId> <kind> <number>)
const HELLO_WORLD_ID = "0x23b3a11b77c09ead2e5a3dcca5235e387d898621d8a67dd11e76976e627a8a42";

test("a repoId hashes 'github:' and the lowercased owner/repo", () => {
  expect(repoIdOf("Codertocat/Hello-World")).toBe(HELLO_WORLD_ID);
});

test("a key encodes the repoId, the kind and the number like the escrow", () => {
  expect(keyOf(HELLO_WORLD_ID, "pr", 2)).toBe("0xd450d8855c118c0473e6c547987e879dc415d1c7486118864711970d76d7b61c");
  expect(keyOf(HELLO_WORLD_ID, "issue", 1)).toBe("0x052067ed48fd9c1bed6df260af72960a13332daac033521ec08cd1b0a8789770");
});

// More vectors from cast, with the Maintainer anvil's second account:
//   cast keccak $(cast abi-encode 'f(address,uint16,uint32,uint256)' <maintainer> <bps> <timeout> <amount>)
//   cast keccak $(cast abi-encode 'f(bytes32,bytes32,bytes32)' <key> <termsHash> <salt>)
const MAINTAINER = "0x70997970C51812dc3A010C7d01b50e0d17dc79C8";

test("a terms hash encodes the Maintainer, the Forfeit share, the Timeout and the amount like the escrow", () => {
  expect(termsHash(MAINTAINER, 5000, 604_800, 1_000_000n)).toBe(
    "0x40961d86342e6ae392cbc1b3adda458fc301ff67ac1ec8478b7fe5bb87eb9d34",
  );
  expect(termsHash(MAINTAINER, 0, 86_400, 50_000_000n)).toBe(
    "0x4bf16988bc9b3351f50c674336c59bba1500ac5bfa4bfed2e0d5953ea86baac0",
  );
});

test("an authorization nonce encodes the key, the terms hash and the salt like the escrow", () => {
  const key = keyOf(HELLO_WORLD_ID, "pr", 2);
  const terms = termsHash(MAINTAINER, 5000, 604_800, 1_000_000n);
  expect(authorizationNonce(key, terms, `0x${"11".repeat(32)}`)).toBe(
    "0x18d522837cf799265489241422d89c50ad7d4771b7b428c8d7c36239b97716e8",
  );
});
