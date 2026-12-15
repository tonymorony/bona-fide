// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {SignatureChecker} from "@openzeppelin/contracts/utils/cryptography/SignatureChecker.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @notice USDC's EIP-3009 entry point that only the payee can call, so no one can redirect the funds.
interface IReceiveWithAuthorizationV2 {
    /// @param from The payer who signed the authorization.
    /// @param to The payee: the escrow.
    /// @param value The amount of USDC.
    /// @param validAfter The authorization is valid strictly after this time.
    /// @param validBefore The authorization is valid strictly before this time.
    /// @param nonce The authorization's unique nonce.
    /// @param signature The payer's signature, 65 bytes for an EOA or whatever its ERC-1271 check accepts.
    function receiveWithAuthorization(
        address from,
        address to,
        uint256 value,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 nonce,
        bytes calldata signature
    ) external;
}

/// @title BonaFideEscrowV2
/// @notice A refundable good-faith Deposit for one GitHub PR or issue, paid in USDC. The contract is immutable: it
/// has no owner or admin, no upgrade path, no pause, and no rescue or sweep function.
/// @dev The deployed `BonaFideEscrow` plus four changes. A Deposit commits to the terms of the Binding it was made
/// under (`termsHash`). A pending Binding expires `BINDING_EXPIRY` after it takes effect. A Forfeit with a share of
/// zero sends the Forfeit sink nothing. The constructor bounds `bindingDelay` and `maxAmount`. The EIP-712 domain,
/// `FORFEIT_TYPEHASH`, `keyOf`, the events and the other errors are the deployed escrow's.
/// `repoId = keccak256("github:" + lowercase("owner/repo"))` is computed off-chain.
contract BonaFideEscrowV2 is EIP712, ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice What a Deposit is for: `PullRequest` is 0 and `Issue` is 1.
    enum Kind {
        PullRequest,
        Issue
    }

    /// @notice Where a Deposit stands. A new Deposit can be made only when the last one is not `Active`.
    enum Status {
        None,
        Active,
        Refunded,
        Forfeited
    }

    /// @notice A repo's Binding: the terms a Deposit is made under.
    /// @param maintainer The Maintainer, who signs Forfeits.
    /// @param forfeitBps The Forfeit share in basis points, at most `MAX_FORFEIT_BPS`.
    /// @param timeout How long the Maintainer has to decide after a Deposit, in seconds.
    /// @param amount The USDC a Deposit holds, at most `maxAmount`.
    struct RepoConfig {
        address maintainer;
        uint16 forfeitBps;
        uint32 timeout;
        uint256 amount;
    }

    /// @notice A Binding the Keeper proposed and nobody has activated yet.
    /// @param config The proposed Binding.
    /// @param effectiveAt When anyone may activate it.
    struct PendingConfig {
        RepoConfig config;
        uint64 effectiveAt;
    }

    /// @notice One Deposit, with the terms it was made under, which no later Binding changes.
    /// @param depositor The address that paid, and the only address a Refund reaches.
    /// @param deadline The Timeout's end: after it no one can Forfeit, and anyone can Refund.
    /// @param status Where the Deposit stands.
    /// @param maintainer The Maintainer snapshotted from the Binding.
    /// @param forfeitBps The Forfeit share snapshotted from the Binding.
    /// @param serial The Deposit's unique number, which a Forfeit signature names.
    /// @param amount The USDC held.
    struct Deposit {
        address depositor;
        uint64 deadline;
        Status status;
        address maintainer;
        uint16 forfeitBps;
        uint64 serial;
        uint256 amount;
    }

    /// @notice The largest Forfeit share a Binding may name: 50%.
    uint16 public constant MAX_FORFEIT_BPS = 5000;
    /// @notice The shortest Timeout a Binding may name.
    uint32 public constant MIN_TIMEOUT = 1 days;
    /// @notice The longest Timeout a Binding may name.
    uint32 public constant MAX_TIMEOUT = 60 days;
    /// @notice The shortest `bindingDelay` the constructor accepts.
    uint64 public constant MIN_BINDING_DELAY = 1 hours;
    /// @notice The longest `bindingDelay` the constructor accepts. A larger one could overflow every proposal.
    uint64 public constant MAX_BINDING_DELAY = 30 days;
    /// @notice The largest `maxAmount` the constructor accepts: 10,000 USDC.
    uint256 public constant MAX_DEPOSIT_LIMIT = 10_000e6;
    /// @notice How long a pending Binding can still be activated after it takes effect.
    uint64 public constant BINDING_EXPIRY = 7 days;
    /// @notice The EIP-712 type of a Forfeit signature.
    bytes32 public constant FORFEIT_TYPEHASH = keccak256("Forfeit(bytes32 key,uint256 serial,uint256 sigDeadline)");

    /// @notice The USDC token. It is standard USDC: no fee on transfer, no rebasing.
    IERC20 public immutable usdc;
    /// @notice The App's signer. It can never take funds or Forfeit.
    address public immutable keeper;
    /// @notice The single address forfeited USDC goes to. At launch it is the Charity router.
    address public immutable forfeitSink;
    /// @notice How long after a proposal a Binding takes effect, in seconds.
    uint64 public immutable bindingDelay;
    /// @notice The most USDC a Binding's `amount` may name.
    uint256 public immutable maxAmount;

    /// @notice The Serial of the last Deposit made; the next one gets this plus one.
    uint64 public lastSerial;
    mapping(bytes32 repoId => RepoConfig) private _active;
    mapping(bytes32 repoId => PendingConfig) private _pending;
    mapping(bytes32 key => Deposit) private _deposits;

    /// @notice The Keeper proposed a Binding. It takes effect at `effectiveAt`, so watch this event.
    event RepoProposed(
        bytes32 indexed repoId,
        address indexed maintainer,
        uint16 forfeitBps,
        uint32 timeout,
        uint256 amount,
        uint64 effectiveAt
    );
    /// @notice A pending Binding became the repo's active one.
    event RepoActivated(
        bytes32 indexed repoId, address indexed maintainer, uint16 forfeitBps, uint32 timeout, uint256 amount
    );
    /// @notice A Deposit was made.
    event Deposited(
        bytes32 indexed key,
        uint64 serial,
        bytes32 indexed repoId,
        Kind kind,
        uint64 number,
        address indexed depositor,
        uint256 amount,
        uint64 deadline
    );
    /// @notice A Deposit was refunded in full to its Depositor, by the Keeper or, after the deadline, by anyone.
    event Refunded(bytes32 indexed key, uint64 serial, address indexed depositor, uint256 amount, bool byKeeper);
    /// @notice A Deposit was forfeited: `forfeited` went to the Forfeit sink and `refunded` to the Depositor.
    event Forfeited(bytes32 indexed key, uint64 serial, uint256 forfeited, uint256 refunded);

    /// @notice An address that must not be zero was zero.
    error ZeroAddress();
    /// @notice The Forfeit sink can't be the Keeper, who would profit from a Forfeit.
    error ForfeitSinkIsKeeper();
    /// @notice The Forfeit sink can't be the escrow itself.
    error ForfeitSinkIsEscrow();
    /// @notice `bindingDelay` is under `MIN_BINDING_DELAY`.
    error BindingDelayTooShort();
    /// @notice `bindingDelay` is over `MAX_BINDING_DELAY`.
    error BindingDelayTooLong();
    /// @notice An amount is zero, or over `maxAmount` (or, in the constructor, `MAX_DEPOSIT_LIMIT`).
    error InvalidAmount();
    /// @notice Only the Keeper may call this.
    error NotKeeper();
    /// @notice A Forfeit share is over `MAX_FORFEIT_BPS`.
    error InvalidForfeitBps();
    /// @notice A Timeout is outside `MIN_TIMEOUT` to `MAX_TIMEOUT`.
    error InvalidTimeout();
    /// @notice The repo has no pending Binding.
    error NoPendingConfig();
    /// @notice The pending Binding's delay has not passed.
    error NotYetEffective();
    /// @notice The pending Binding took effect more than `BINDING_EXPIRY` ago. The Keeper must propose it again.
    error BindingExpired();
    /// @notice The repo has no active Binding.
    error RepoNotActive();
    /// @notice The active Binding's terms are not the ones the caller committed to.
    error TermsChanged();
    /// @notice The PR or issue already has an active Deposit.
    error DepositAlreadyActive();
    /// @notice The deadline has not passed, so only the Keeper can Refund.
    error DeadlineNotReached();
    /// @notice The Deposit is not `Active`.
    error DepositNotActive();
    /// @notice The Maintainer's Forfeit signature is not valid.
    error InvalidSignature();
    /// @notice The deadline has passed, so no one can Forfeit.
    error DeadlinePassed();
    /// @notice The Forfeit signature's own deadline has passed.
    error SignatureExpired();

    /// @param usdc_ The USDC token.
    /// @param keeper_ The Keeper.
    /// @param forfeitSink_ The Forfeit sink: not zero, not the Keeper, not the escrow.
    /// @param bindingDelay_ Seconds from a proposal to its taking effect, from `MIN_BINDING_DELAY` to
    /// `MAX_BINDING_DELAY`.
    /// @param maxAmount_ The most a Binding's `amount` may name: above zero, at most `MAX_DEPOSIT_LIMIT`.
    constructor(IERC20 usdc_, address keeper_, address forfeitSink_, uint64 bindingDelay_, uint256 maxAmount_)
        EIP712("BonaFide", "1")
    {
        if (address(usdc_) == address(0) || keeper_ == address(0) || forfeitSink_ == address(0)) revert ZeroAddress();
        if (forfeitSink_ == keeper_) revert ForfeitSinkIsKeeper();
        if (forfeitSink_ == address(this)) revert ForfeitSinkIsEscrow();
        if (bindingDelay_ < MIN_BINDING_DELAY) revert BindingDelayTooShort();
        if (bindingDelay_ > MAX_BINDING_DELAY) revert BindingDelayTooLong();
        if (maxAmount_ == 0 || maxAmount_ > MAX_DEPOSIT_LIMIT) revert InvalidAmount();
        usdc = usdc_;
        keeper = keeper_;
        forfeitSink = forfeitSink_;
        bindingDelay = bindingDelay_;
        maxAmount = maxAmount_;
    }

    /// @notice Propose a repo's Binding, replacing any pending one, expired or not. It takes effect `bindingDelay`
    /// from now. Only the Keeper can call it.
    /// @param repoId The repo.
    /// @param maintainer The Maintainer, who signs Forfeits.
    /// @param forfeitBps The Forfeit share, at most `MAX_FORFEIT_BPS`.
    /// @param timeout The Timeout in seconds, from `MIN_TIMEOUT` to `MAX_TIMEOUT`.
    /// @param amount The Deposit amount, above zero and at most `maxAmount`.
    function proposeRepo(bytes32 repoId, address maintainer, uint16 forfeitBps, uint32 timeout, uint256 amount)
        external
    {
        if (msg.sender != keeper) revert NotKeeper();
        if (maintainer == address(0)) revert ZeroAddress();
        if (forfeitBps > MAX_FORFEIT_BPS) revert InvalidForfeitBps();
        if (timeout < MIN_TIMEOUT || timeout > MAX_TIMEOUT) revert InvalidTimeout();
        if (amount == 0 || amount > maxAmount) revert InvalidAmount();
        uint64 effectiveAt = uint64(block.timestamp) + bindingDelay;
        _pending[repoId] = PendingConfig(RepoConfig(maintainer, forfeitBps, timeout, amount), effectiveAt);
        emit RepoProposed(repoId, maintainer, forfeitBps, timeout, amount, effectiveAt);
    }

    /// @notice Make a repo's pending Binding its active one. Anyone can call it from `effectiveAt` until
    /// `BINDING_EXPIRY` later. An existing Deposit keeps its own terms.
    /// @param repoId The repo.
    function activateRepo(bytes32 repoId) external {
        PendingConfig memory p = _pending[repoId];
        if (p.config.maintainer == address(0)) revert NoPendingConfig();
        if (block.timestamp < p.effectiveAt) revert NotYetEffective();
        if (block.timestamp > uint256(p.effectiveAt) + BINDING_EXPIRY) revert BindingExpired();
        _active[repoId] = p.config;
        delete _pending[repoId];
        emit RepoActivated(repoId, p.config.maintainer, p.config.forfeitBps, p.config.timeout, p.config.amount);
    }

    /// @notice Make a Deposit from the caller's own USDC, which it must have approved to the escrow. The Deposit is
    /// made only if the active Binding's terms hash to `expectedTermsHash`.
    /// @param repoId The repo; it needs an active Binding.
    /// @param kind Whether the Deposit is for a PR or an issue.
    /// @param number The PR's or issue's number.
    /// @param expectedTermsHash `termsHash` of the terms the caller agreed to, from `activeTermsHash(repoId)`.
    function deposit(bytes32 repoId, Kind kind, uint64 number, bytes32 expectedTermsHash) external nonReentrant {
        (, uint256 amount, bytes32 terms) = _record(repoId, kind, number, msg.sender);
        if (terms != expectedTermsHash) revert TermsChanged();
        usdc.safeTransferFrom(msg.sender, address(this), amount);
    }

    /// @notice Make a Deposit from `from`'s USDC with one signature and no `approve`. Anyone, usually the App, can
    /// submit it and pay the gas. The signature is USDC's EIP-3009 `ReceiveWithAuthorization`, with `to` the escrow,
    /// `value` the active Binding's amount and `nonce = authorizationNonce(key, activeTermsHash(repoId), salt)`. If
    /// the active Binding's terms differ from the ones `from` signed under, USDC rejects the signature and nothing
    /// moves.
    /// @param repoId The repo; it needs an active Binding.
    /// @param kind Whether the Deposit is for a PR or an issue.
    /// @param number The PR's or issue's number.
    /// @param from The Depositor, who signed, and to whom every Refund goes.
    /// @param validAfter The authorization is valid strictly after this time.
    /// @param validBefore The authorization is valid strictly before this time.
    /// @param salt The salt `from` signed into the nonce.
    /// @param signature `from`'s signature: 65 bytes `r || s || v` for an EOA, or what its ERC-1271 check accepts.
    function depositWithAuthorization(
        bytes32 repoId,
        Kind kind,
        uint64 number,
        address from,
        uint256 validAfter,
        uint256 validBefore,
        bytes32 salt,
        bytes calldata signature
    ) external nonReentrant {
        (bytes32 key, uint256 amount, bytes32 terms) = _record(repoId, kind, number, from);
        IReceiveWithAuthorizationV2(address(usdc))
            .receiveWithAuthorization(
                from, address(this), amount, validAfter, validBefore, authorizationNonce(key, terms, salt), signature
            );
    }

    /// @notice Refund a Deposit in full to its Depositor. The Keeper can at any time; anyone can once the deadline
    /// has passed.
    /// @param key The Deposit's key, from `keyOf`.
    function refund(bytes32 key) external nonReentrant {
        Deposit storage d = _deposits[key];
        if (d.status != Status.Active) revert DepositNotActive();
        bool byKeeper = msg.sender == keeper;
        if (!byKeeper && block.timestamp < d.deadline) revert DeadlineNotReached();

        d.status = Status.Refunded;
        emit Refunded(key, d.serial, d.depositor, d.amount, byKeeper);
        usdc.safeTransfer(d.depositor, d.amount);
    }

    /// @notice Forfeit a Deposit with its Maintainer's signature, before its deadline. The forfeited share goes to
    /// the Forfeit sink and the rest back to the Depositor. A share of zero sends the sink nothing. Anyone can relay it.
    /// @param key The Deposit's key, from `keyOf`.
    /// @param sigDeadline The last second the signature is valid.
    /// @param signature The Maintainer's EIP-712 signature over `Forfeit(key, serial, sigDeadline)`: an EOA's, or
    /// what an ERC-1271 wallet accepts.
    function forfeit(bytes32 key, uint256 sigDeadline, bytes calldata signature) external nonReentrant {
        Deposit storage d = _deposits[key];
        if (d.status != Status.Active) revert DepositNotActive();
        if (block.timestamp >= d.deadline) revert DeadlinePassed();
        if (block.timestamp > sigDeadline) revert SignatureExpired();
        bytes32 digest = _hashTypedDataV4(keccak256(abi.encode(FORFEIT_TYPEHASH, key, uint256(d.serial), sigDeadline)));
        if (!SignatureChecker.isValidSignatureNowCalldata(d.maintainer, digest, signature)) revert InvalidSignature();

        d.status = Status.Forfeited;
        address depositor = d.depositor;
        uint256 forfeited = d.amount * d.forfeitBps / 10_000;
        uint256 refunded = d.amount - forfeited;
        emit Forfeited(key, d.serial, forfeited, refunded);
        if (forfeited != 0) usdc.safeTransfer(forfeitSink, forfeited);
        usdc.safeTransfer(depositor, refunded);
    }

    /// @notice A Deposit by its key; `status` is `None` for a key never used.
    /// @param key The Deposit's key, from `keyOf`.
    function depositOf(bytes32 key) external view returns (Deposit memory) {
        return _deposits[key];
    }

    /// @notice A repo's active Binding; its `maintainer` is zero when it has none.
    /// @param repoId The repo.
    function activeConfig(bytes32 repoId) external view returns (RepoConfig memory) {
        return _active[repoId];
    }

    /// @notice A repo's pending Binding and when it takes effect; `effectiveAt` is zero when it has none. Check it
    /// before a Deposit: the active Binding can change in between.
    /// @param repoId The repo.
    function pendingConfig(bytes32 repoId) external view returns (RepoConfig memory config, uint64 effectiveAt) {
        PendingConfig storage p = _pending[repoId];
        return (p.config, p.effectiveAt);
    }

    /// @notice The hash a Deposit commits to for a Binding's terms.
    /// @param maintainer The Maintainer.
    /// @param forfeitBps The Forfeit share.
    /// @param timeout The Timeout in seconds.
    /// @param amount The Deposit amount.
    /// @return `keccak256(abi.encode(maintainer, forfeitBps, timeout, amount))`.
    function termsHash(address maintainer, uint16 forfeitBps, uint32 timeout, uint256 amount)
        public
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(maintainer, forfeitBps, timeout, amount));
    }

    /// @notice The `termsHash` of a repo's active Binding.
    /// @param repoId The repo.
    /// @return The hash, or zero when the repo has no active Binding.
    function activeTermsHash(bytes32 repoId) external view returns (bytes32) {
        RepoConfig memory repo = _active[repoId];
        if (repo.maintainer == address(0)) return bytes32(0);
        return termsHash(repo.maintainer, repo.forfeitBps, repo.timeout, repo.amount);
    }

    /// @notice The key of a PR's or issue's Deposit.
    /// @param repoId The repo.
    /// @param kind Whether it is a PR or an issue.
    /// @param number The PR's or issue's number.
    /// @return `keccak256(abi.encode(repoId, kind, number))`.
    function keyOf(bytes32 repoId, Kind kind, uint64 number) public pure returns (bytes32) {
        return keccak256(abi.encode(repoId, kind, number));
    }

    /// @notice The EIP-3009 nonce a one-signature Deposit's authorization must carry. It ties the authorization to
    /// one PR or issue and to the terms it was signed under.
    /// @param key The Deposit's key, from `keyOf`.
    /// @param termsHash_ The `termsHash` the signer agreed to.
    /// @param salt The signer's salt.
    /// @return `keccak256(abi.encode(key, termsHash_, salt))`.
    function authorizationNonce(bytes32 key, bytes32 termsHash_, bytes32 salt) public pure returns (bytes32) {
        return keccak256(abi.encode(key, termsHash_, salt));
    }

    function _record(bytes32 repoId, Kind kind, uint64 number, address depositor)
        private
        returns (bytes32 key, uint256 amount, bytes32 terms)
    {
        RepoConfig memory repo = _active[repoId];
        if (repo.maintainer == address(0)) revert RepoNotActive();
        key = keyOf(repoId, kind, number);
        if (_deposits[key].status == Status.Active) revert DepositAlreadyActive();
        uint64 serial = ++lastSerial;
        uint64 deadline = uint64(block.timestamp) + repo.timeout;
        _deposits[key] =
            Deposit(depositor, deadline, Status.Active, repo.maintainer, repo.forfeitBps, serial, repo.amount);
        emit Deposited(key, serial, repoId, kind, number, depositor, repo.amount, deadline);
        return (key, repo.amount, termsHash(repo.maintainer, repo.forfeitBps, repo.timeout, repo.amount));
    }
}
