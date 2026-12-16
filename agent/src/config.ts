import { arcMainnet, arcTestnet, USDC_DECIMALS } from "@bona-fide/sdk";
import { createPublicClient, getAddress, http, isAddress, isAddressEqual, type Address } from "viem";

export interface Config {
  rpcUrl: string;
  escrow: Address;
  /** The most the tools will prepare or submit for one Deposit, in USDC base units. */
  maxDeposit: bigint;
  appUrl: string | undefined;
  /** The Bounty wallet factory, or null where none is known. */
  bountyFactory: Address | null;
  /** The block explorer of the Bona Fide deployment with this escrow, or null for another escrow. */
  explorerUrl: string | null;
}

export const DEFAULT_RPC_URL = "https://rpc.testnet.arc.io";
const DEFAULT_MAX_DEPOSIT_USDC = "5";

/**
 * Reads the server's settings from environment variables, or throws saying what to fix. `chainId` is the one
 * the RPC reports: the escrow has one address on both of Arc's networks, so it says which one this is.
 * Without it, or with a chain that isn't one of Arc's, no explorer or Bounty wallet factory is assumed.
 */
export function loadConfig(env: Record<string, string | undefined>, chainId?: number): Config {
  const escrow = env.ESCROW_ADDRESS;
  if (!escrow) throw new Error("Set ESCROW_ADDRESS to the address of the Bona Fide escrow on Arc.");
  if (!isAddress(escrow)) throw new Error("ESCROW_ADDRESS must be an address, such as 0x1234…abcd.");
  const appUrl = env.APP_URL || undefined;
  if (appUrl !== undefined && !URL.canParse(appUrl)) {
    throw new Error("APP_URL must be the Bona Fide App's full URL, such as https://app.example.");
  }
  const factory = env.BOUNTY_FACTORY_ADDRESS || undefined;
  if (factory !== undefined && !isAddress(factory)) {
    throw new Error("BOUNTY_FACTORY_ADDRESS must be an address, such as 0x1234…abcd.");
  }
  const rpcUrl = env.RPC_URL || DEFAULT_RPC_URL;
  // Bona Fide's own escrows come with their factory and explorer, when the chain the RPC reports has this escrow.
  const known = [arcMainnet, arcTestnet].filter((candidate) => isAddressEqual(candidate.escrow, escrow));
  const deployment =
    chainId === undefined
      ? known.length === 1
        ? known[0]
        : undefined
      : known.find((candidate) => candidate.chainId === chainId);
  return {
    rpcUrl,
    escrow: getAddress(escrow),
    maxDeposit: parseUsdc(env.MAX_DEPOSIT_USDC || DEFAULT_MAX_DEPOSIT_USDC),
    appUrl,
    bountyFactory: factory ? getAddress(factory) : deployment?.bountyFactory || null,
    explorerUrl: deployment?.explorerUrl ?? null,
  };
}

function parseUsdc(text: string): bigint {
  const match = /^(\d+)(?:\.(\d{1,6}))?$/.exec(text.trim());
  const amount = match
    ? BigInt(match[1]!) * 10n ** BigInt(USDC_DECIMALS) + BigInt((match[2] ?? "").padEnd(USDC_DECIMALS, "0"))
    : 0n;
  if (amount <= 0n)
    throw new Error("MAX_DEPOSIT_USDC must be a USDC amount above 0 with at most 6 decimals, such as 5 or 0.5.");
  return amount;
}

/** The chain id the RPC reports, or undefined when it can't be read in ten seconds. */
async function rpcChainId(rpcUrl: string): Promise<number | undefined> {
  try {
    return await createPublicClient({ transport: http(rpcUrl, { timeout: 10_000, retryCount: 0 }) }).getChainId();
  } catch {
    return undefined;
  }
}

/** loadConfig, with the network taken from the RPC's chain id. An RPC that doesn't answer leaves it unknown. */
export async function configFromEnv(
  env: Record<string, string | undefined>,
  readChainId: (rpcUrl: string) => Promise<number | undefined> = rpcChainId,
): Promise<Config> {
  const { rpcUrl } = loadConfig(env);
  return loadConfig(env, await readChainId(rpcUrl));
}
