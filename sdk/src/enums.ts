// The contracts' enums in order: a value's index is its code on-chain.

/** The escrow's Deposit Status. */
export const DEPOSIT_STATUSES = ["none", "active", "refunded", "forfeited"] as const;
export type DepositStatus = (typeof DEPOSIT_STATUSES)[number];

/** A Bounty wallet's Bounty Status. */
export const BOUNTY_STATUSES = ["none", "open", "paid", "cancelled"] as const;
export type BountyStatus = (typeof BOUNTY_STATUSES)[number];

/** A Bounty wallet's Method: who paid a Payout. */
export const PAYOUT_METHODS = ["keeper", "signature", "owner"] as const;
export type PayoutMethod = (typeof PAYOUT_METHODS)[number];

/**
 * How long after it takes effect a pending Binding can still be activated: the escrow's BINDING_EXPIRY.
 * Later the Keeper must propose it again.
 */
export const BINDING_EXPIRY_SECONDS = 7 * 86_400;
