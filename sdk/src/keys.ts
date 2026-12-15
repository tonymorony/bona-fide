import { encodeAbiParameters, keccak256, stringToBytes, type Address, type Hex } from "viem";

/** The escrow's Kind enum in order: a kind's index is its code on-chain. */
export const KINDS = ["pr", "issue"] as const;
export type Kind = (typeof KINDS)[number];

export function kindCode(kind: Kind): number {
  return KINDS.indexOf(kind);
}

/**
 * A GitHub repo's id in the escrow and the Bounty wallets: the hash of "github:" and its owner/name,
 * lowercased. GitHub keeps a repo's case in links, but the escrow knows it lowercased.
 */
export function repoIdOf(repo: string): Hex {
  return keccak256(stringToBytes(`github:${repo.toLowerCase()}`));
}

/** One PR's or issue's Deposit key, as the escrow's keyOf computes it. */
export function keyOf(repoId: Hex, kind: Kind, number: number): Hex {
  return keccak256(
    encodeAbiParameters(
      [{ type: "bytes32" }, { type: "uint8" }, { type: "uint64" }],
      [repoId, kindCode(kind), BigInt(number)],
    ),
  );
}

/**
 * The hash a Deposit commits to for a Binding's terms, as the escrow's termsHash computes it. Compute
 * it from the terms the Contributor was shown, never from an RPC's activeTermsHash: a Deposit made
 * under the hash an RPC invented would commit the Contributor to terms they never saw.
 *
 * `forfeitBps` is basis points, `timeout` seconds and `amount` USDC base units.
 */
export function termsHash(maintainer: Address, forfeitBps: number, timeout: number, amount: bigint): Hex {
  return keccak256(
    encodeAbiParameters(
      [{ type: "address" }, { type: "uint16" }, { type: "uint32" }, { type: "uint256" }],
      [maintainer, forfeitBps, timeout, amount],
    ),
  );
}

/**
 * The EIP-3009 nonce that ties a signed authorization to one Deposit key and to the terms it was signed
 * under, as the escrow's authorizationNonce computes it. If the Binding's terms change before the
 * authorization is used, the escrow computes another nonce and USDC rejects the signature. Compute it
 * locally, from the `termsHash` of the Binding the Contributor was shown, so a wrong RPC answer can't
 * point a signature at another PR or issue, or at terms nobody agreed to.
 */
export function authorizationNonce(key: Hex, termsHash: Hex, salt: Hex): Hex {
  return keccak256(
    encodeAbiParameters([{ type: "bytes32" }, { type: "bytes32" }, { type: "bytes32" }], [key, termsHash, salt]),
  );
}
