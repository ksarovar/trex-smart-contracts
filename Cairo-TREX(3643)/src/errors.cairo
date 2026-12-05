//! Revert reasons. Cairo short strings are limited to 31 characters, so long Solidity messages are
//! shortened; the original Solidity string is given next to each constant.

// ---------------------------------------------------------------- common
pub const ZERO_ADDRESS: felt252 = 'invalid argument - zero address';
pub const EMPTY_STRING: felt252 = 'invalid argument - empty string';
pub const LENGTH_MISMATCH: felt252 = 'array lengths differ';
pub const NOT_AGENT: felt252 = 'AgentRole: caller not Agent'; // AgentRole: caller does not have the Agent role
pub const ALREADY_AGENT: felt252 = 'Roles: account already has role';
pub const NOT_AN_AGENT: felt252 = 'Roles: account has no role'; // Roles: account does not have role

// ---------------------------------------------------------------- token
pub const PAUSED: felt252 = 'Pausable: paused';
pub const NOT_PAUSED: felt252 = 'Pausable: not paused';
pub const DECIMALS: felt252 = 'decimals between 0 and 18';
pub const WALLET_FROZEN: felt252 = 'wallet is frozen';
pub const INSUFFICIENT_BALANCE: felt252 = 'Insufficient Balance';
pub const TRANSFER_NOT_POSSIBLE: felt252 = 'Transfer not possible';
pub const SENDER_BALANCE_TOO_LOW: felt252 = 'sender balance too low';
pub const NOT_VERIFIED: felt252 = 'Identity is not verified.';
pub const COMPLIANCE_NOT_FOLLOWED: felt252 = 'Compliance not followed';
pub const BURN_EXCEEDS_BALANCE: felt252 = 'cannot burn more than balance';
pub const FREEZE_EXCEEDS_BALANCE: felt252 = 'Amount exceeds available bal'; // Amount exceeds available balance
pub const UNFREEZE_EXCEEDS_FROZEN: felt252 = 'Amount > frozen tokens'; // Amount should be less than or equal to frozen tokens
pub const NO_TOKENS_TO_RECOVER: felt252 = 'no tokens to recover';
pub const RECOVERY_NOT_POSSIBLE: felt252 = 'Recovery not possible';
pub const INSUFFICIENT_ALLOWANCE: felt252 = 'ERC20: insufficient allowance'; // Solidity: arithmetic panic 0x11
pub const ALLOWANCE_BELOW_ZERO: felt252 = 'ERC20: allowance below zero'; // Solidity: arithmetic panic 0x11
pub const APPROVE_TO_ZERO: felt252 = 'ERC20: approve to 0 address'; // ERC20: approve to the zero address
pub const APPROVE_FROM_ZERO: felt252 = 'ERC20: approve from 0 address';
pub const TRANSFER_FROM_ZERO: felt252 = 'ERC20: transfer from 0 address';
pub const TRANSFER_TO_ZERO: felt252 = 'ERC20: transfer to 0 address';
pub const MINT_TO_ZERO: felt252 = 'ERC20: mint to the zero address';
pub const BURN_FROM_ZERO: felt252 = 'ERC20: burn from 0 address';
pub const ALREADY_INITIALIZED: felt252 = 'already initialized';

// ---------------------------------------------------------------- proxy / implementation authority
pub const ONLY_CURRENT_IA: felt252 = 'only current IA can call'; // only current implementationAuthority can call
pub const INVALID_IA: felt252 = 'invalid Implementation Auth'; // invalid Implementation Authority
pub const ONLY_REFERENCE: felt252 = 'only reference can call';
pub const REFERENCE_CANNOT_FETCH: felt252 = 'cannot call on reference'; // cannot call on reference contract
pub const VERSION_FETCHED: felt252 = 'version fetched already';
pub const ONLY_REFERENCE_DEPLOYS: felt252 = 'only reference deploys new IAs'; // only reference contract can deploy new IAs
pub const NOT_OWNER_OF_ALL: felt252 = 'caller NOT owner of all'; // caller NOT owner of all contracts impacted
pub const IA_VERSION_MISMATCH: felt252 = 'new IA version mismatch'; // version of new IA has to be the same as current IA
pub const IA_NOT_REFERENCE: felt252 = 'new IA is NOT reference'; // new IA is NOT reference contract
pub const IA_INVALID: felt252 = 'invalid IA';
pub const ONLY_REFERENCE_ADDS: felt252 = 'ONLY reference adds versions'; // ONLY reference contract can add versions
pub const VERSION_EXISTS: felt252 = 'version already exists';
pub const VERSION_IN_USE: felt252 = 'version already in use';
pub const VERSION_UNKNOWN: felt252 = 'non existing version'; // invalid argument - non existing version
pub const ONLY_REFERENCE_IA_DEPLOYS: felt252 = 'only reference IA can deploy';
pub const NO_IMPLEMENTATION: felt252 = 'no implementation for kind';

// ---------------------------------------------------------------- registries
pub const TOO_MANY_TOPICS: felt252 = 'cannot require > 15 topics'; // cannot require more than 15 topics
pub const TOPIC_EXISTS: felt252 = 'claimTopic already exists';
pub const ISSUER_EXISTS: felt252 = 'trusted Issuer already exists';
pub const EMPTY_TOPICS: felt252 = 'claim topics cannot be empty'; // trusted claim topics cannot be empty
pub const TOO_MANY_ISSUER_TOPICS: felt252 = 'cannot have > 15 claim topics'; // cannot have more than 15 claim topics
pub const TOO_MANY_ISSUERS: felt252 = 'cannot have > 50 issuers'; // cannot have more than 50 trusted issuers
pub const NOT_TRUSTED: felt252 = 'NOT a trusted issuer';
pub const ISSUER_DOES_NOT_EXIST: felt252 = 'trusted Issuer doesnt exist'; // trusted Issuer doesn't exist
pub const ALREADY_STORED: felt252 = 'address stored already';
pub const NOT_STORED: felt252 = 'address not stored yet';
pub const TOO_MANY_IR: felt252 = 'cannot bind > 300 IR to 1 IRS'; // cannot bind more than 300 IR to 1 IRS
pub const IR_NOT_STORED: felt252 = 'identity registry not stored'; // identity registry is not stored

// ---------------------------------------------------------------- compliance
pub const ONLY_OWNER_OR_TOKEN: felt252 = 'only owner or token can call';
pub const TOKEN_NOT_BOUND: felt252 = 'This token is not bound';
pub const MODULE_ALREADY_BOUND: felt252 = 'module already bound';
pub const TOO_MANY_MODULES: felt252 = 'cannot add more than 25 modules';
pub const CANNOT_BIND: felt252 = 'compliance not suitable'; // compliance is not suitable for binding to the module
pub const MODULE_NOT_BOUND: felt252 = 'module not bound';
pub const CALL_ONLY_BOUND_MODULE: felt252 = 'call only on bound module';
pub const NOT_BOUND_TOKEN: felt252 = 'address is not a bound token'; // error : this address is not a token bound to the compliance contract
pub const NO_VALUE_TRANSFER: felt252 = 'no value transfer'; // invalid argument - no value transfer
pub const NO_VALUE_MINT: felt252 = 'no value mint'; // invalid argument - no value mint
pub const NO_VALUE_BURN: felt252 = 'no value burn'; // invalid argument - no value burn
pub const COMPLIANCE_ALREADY_BOUND: felt252 = 'compliance already bound';
pub const ONLY_COMPLIANCE: felt252 = 'only compliance contract call'; // only compliance contract can call
pub const ONLY_BOUND_COMPLIANCE: felt252 = 'only bound compliance can call';
pub const COMPLIANCE_NOT_BOUND: felt252 = 'compliance not bound';
pub const AGENT_REGISTERED: felt252 = 'Agent is already registered'; // This Agent is already registered
pub const AGENT_NOT_REGISTERED: felt252 = 'Agent not registered yet'; // This Agent is not registered yet
pub const NOT_ADMIN: felt252 = 'only Admin address'; // can be called only by Admin address
pub const COUNTRY_RESTRICTED: felt252 = 'country already restricted';
pub const COUNTRY_NOT_RESTRICTED: felt252 = 'country not restricted';
pub const COUNTRY_WHITELISTED: felt252 = 'country already whitelisted';
pub const COUNTRY_NOT_WHITELISTED: felt252 = 'country not whitelisted';
pub const POST_TRANSFER_TOO_HIGH: felt252 = 'post-transfer balance too high';
pub const POST_MINT_TOO_HIGH: felt252 = 'post-minting balance too high';
pub const CANNOT_MINT_MORE: felt252 = 'cannot mint more tokens';
pub const TRANSFER_APPROVED: felt252 = 'transfer already approved';
pub const TRANSFER_NOT_APPROVED: felt252 = 'transfer not approved yet';
pub const ALREADY_EXCHANGE: felt252 = 'ONCHAINID already exchange'; // ONCHAINID already tagged as exchange
pub const NOT_EXCHANGE: felt252 = 'ONCHAINID not tagged exchange'; // ONCHAINID not tagged as exchange

// ---------------------------------------------------------------- ONCHAINID
pub const NOT_MANAGER: felt252 = 'Permissions: no management key'; // Permissions: Sender does not have management key
pub const NOT_CLAIM_KEY: felt252 = 'Permissions: no claim key'; // Permissions: Sender does not have claim signer key
pub const KEY_HAS_PURPOSE: felt252 = 'Conflict: Key has purpose'; // Conflict: Key already has purpose
pub const KEY_NOT_REGISTERED: felt252 = 'NonExisting: Key not registered'; // NonExisting: Key isn't registered
pub const KEY_NO_PURPOSE: felt252 = 'NonExisting: no such purpose'; // NonExisting: Key doesn't have such purpose
pub const INVALID_CLAIM: felt252 = 'invalid claim';
pub const NO_SUCH_CLAIM: felt252 = 'NonExisting: no claim'; // NonExisting: There is no claim with this ID
pub const NO_SUCH_EXECUTION: felt252 = 'non-existing execution'; // Cannot approve a non-existing execution
pub const ALREADY_EXECUTED: felt252 = 'Request already executed';
pub const NOT_ACTION_KEY: felt252 = 'Sender does not have action key';
pub const NO_MANAGEMENT_KEY: felt252 = 'Sender has no management key'; // Sender does not have management key
pub const ALREADY_REVOKED: felt252 = 'Conflict: Claim already revoked';
pub const ALREADY_INITIALIZED_ID: felt252 = 'Initial key was already setup.';
pub const LIBRARY_FORBIDDEN: felt252 = 'library contract forbidden'; // Interacting with the library contract is forbidden.
// IdFactory
pub const ALREADY_FACTORY: felt252 = 'already a factory';
pub const NOT_FACTORY: felt252 = 'not a factory';
pub const SALT_TAKEN: felt252 = 'salt already taken';
pub const WALLET_LINKED: felt252 = 'wallet already linked'; // wallet already linked to an identity
pub const EMPTY_KEYS: felt252 = 'empty list of keys'; // invalid argument - empty list of keys
pub const WALLET_IN_KEYS: felt252 = 'wallet also in management keys'; // invalid argument - wallet is also listed in management keys
pub const ONLY_FACTORY_OR_OWNER: felt252 = 'only Factory or owner can call';
pub const TOKEN_LINKED: felt252 = 'token already linked'; // token already linked to an identity
pub const WALLET_NOT_LINKED: felt252 = 'wallet not linked'; // wallet not linked to an identity contract
pub const NEW_WALLET_LINKED: felt252 = 'new wallet already linked';
pub const TOKEN_ADDRESS: felt252 = 'invalid argument - token addr'; // invalid argument - token address
pub const MAX_WALLETS: felt252 = 'max wallets per ID exceeded'; // max amount of wallets per ID exceeded
pub const UNLINK_SELF: felt252 = 'cannot be called on sender'; // cannot be called on sender address
pub const ONLY_LINKED_UNLINK: felt252 = 'only linked wallet can unlink'; // only a linked wallet can unlink
// Gateway
pub const TOO_MANY_SIGNERS: felt252 = 'TooManySigners';
pub const SIGNER_APPROVED: felt252 = 'SignerAlreadyApproved';
pub const SIGNER_NOT_APPROVED: felt252 = 'SignerAlreadyNotApproved';
pub const EXPIRED_SIGNATURE: felt252 = 'ExpiredSignature';
pub const UNAPPROVED_SIGNER: felt252 = 'UnapprovedSigner';
pub const REVOKED_SIGNATURE: felt252 = 'RevokedSignature';
pub const SIGNATURE_REVOKED: felt252 = 'SignatureAlreadyRevoked';
pub const SIGNATURE_NOT_REVOKED: felt252 = 'SignatureNotRevoked';
pub const FACTORY_CALL_FAILED: felt252 = 'call to factory failed'; // Gateway: call to factory failed
// Verifier
pub const SENDER_NOT_VERIFIED: felt252 = 'sender is not verified';

// ---------------------------------------------------------------- factory / gateway
pub const TOKEN_DEPLOYED: felt252 = 'token already deployed';
pub const CLAIM_PATTERN: felt252 = 'claim pattern not valid';
pub const MAX_ISSUERS: felt252 = 'max 5 claim issuers'; // max 5 claim issuers at deployment
pub const MAX_TOPICS: felt252 = 'max 5 claim topics'; // max 5 claim topics at deployment
pub const MAX_AGENTS: felt252 = 'max 5 agents at deployment';
pub const MAX_MODULE_ACTIONS: felt252 = 'max 30 module actions'; // max 30 module actions at deployment
pub const COMPLIANCE_PATTERN: felt252 = 'invalid compliance pattern';
pub const PUBLIC_ENABLED: felt252 = 'PublicDeploymentAlreadyEnabled';
pub const PUBLIC_DISABLED: felt252 = 'PublicDeploymentAlreadyDisabld';
pub const FEES_ENABLED: felt252 = 'DeploymentFeesAlreadyEnabled';
pub const FEES_DISABLED: felt252 = 'DeploymentFeesAlreadyDisabled';
pub const ONLY_ADMIN: felt252 = 'OnlyAdminCall';
pub const BATCH_MAX: felt252 = 'BatchMaxLengthExceeded';
pub const DEPLOYER_EXISTS: felt252 = 'DeployerAlreadyExists';
pub const DEPLOYER_NOT_EXISTS: felt252 = 'DeployerDoesNotExist';
pub const DISCOUNT_RANGE: felt252 = 'DiscountOutOfRange';
pub const PUBLIC_NOT_ALLOWED: felt252 = 'PublicDeploymentsNotAllowed';
pub const CANNOT_DEPLOY_ON_BEHALF: felt252 = 'PublicCannotDeployOnBehalf';
pub const FEE_TRANSFER_FAILED: felt252 = 'fee transfer failed';
