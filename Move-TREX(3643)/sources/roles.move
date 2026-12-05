/// Ownership and agent roles for every T-REX "contract" object.
///
/// Port of OpenZeppelin `Ownable` / `OwnableUpgradeable`, T-REX `AgentRole` / `AgentRoleUpgradeable`
/// and the `Roles` library. In Solidity each contract inherits these; on Aptos every component
/// (token, registries, compliance, factory, ...) is an object, and its owner / agents are stored
/// in `Ownable` / `AgentRole` resources at the object address.
module trex::roles {
    use std::signer;
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;


    /// Ownable: caller is not the owner
    const E_NOT_OWNER: u64 = 1;
    /// Ownable: new owner is the zero address
    const E_ZERO_OWNER: u64 = 2;
    /// AgentRole: caller does not have the Agent role
    const E_NOT_AGENT: u64 = 3;
    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 4;
    /// Roles: account already has role
    const E_ALREADY_AGENT: u64 = 5;
    /// Roles: account does not have role
    const E_NOT_AN_AGENT: u64 = 6;
    /// The object has no Ownable resource
    const E_NO_OWNABLE: u64 = 7;
    /// The object has no AgentRole resource
    const E_NO_AGENT_ROLE: u64 = 8;

    struct Ownable has key {
        owner: address,
    }

    struct AgentRole has key {
        agents: Table<address, bool>,
    }

    #[event]
    struct OwnershipTransferred has drop, store {
        object: address,
        previous_owner: address,
        new_owner: address,
    }

    #[event]
    struct AgentAdded has drop, store {
        object: address,
        agent: address,
    }

    #[event]
    struct AgentRemoved has drop, store {
        object: address,
        agent: address,
    }

    // ------------------------------------------------------------------ initialisation (package only)

    public(package) fun init_ownable(object_signer: &signer, owner: address) {
        let object = signer::address_of(object_signer);
        move_to(object_signer, Ownable { owner });
        event::emit(OwnershipTransferred { object, previous_owner: @0x0, new_owner: owner });
    }

    public(package) fun init_agent_role(object_signer: &signer) {
        move_to(object_signer, AgentRole { agents: table::new() });
    }

    // ------------------------------------------------------------------ Ownable

    #[view]
    public fun owner(object: address): address acquires Ownable {
        assert!(exists<Ownable>(object), E_NO_OWNABLE);
        Ownable[object].owner
    }

    public fun is_owner(object: address, account: address): bool acquires Ownable {
        exists<Ownable>(object) && Ownable[object].owner == account
    }

    public fun assert_owner(caller: &signer, object: address) acquires Ownable {
        assert!(is_owner(object, signer::address_of(caller)), E_NOT_OWNER);
    }

    /// OZ `transferOwnership`
    public entry fun transfer_ownership(caller: &signer, object: address, new_owner: address) acquires Ownable {
        assert_owner(caller, object);
        assert!(new_owner != @0x0, E_ZERO_OWNER);
        let ownable = &mut Ownable[object];
        let previous_owner = ownable.owner;
        ownable.owner = new_owner;
        event::emit(OwnershipTransferred { object, previous_owner, new_owner });
    }

    /// OZ `renounceOwnership`: leaves the object without owner (owner-only functions become unusable).
    public entry fun renounce_ownership(caller: &signer, object: address) acquires Ownable {
        assert_owner(caller, object);
        let ownable = &mut Ownable[object];
        let previous_owner = ownable.owner;
        ownable.owner = @0x0;
        event::emit(OwnershipTransferred { object, previous_owner, new_owner: @0x0 });
    }

    // ------------------------------------------------------------------ AgentRole

    /// `AgentRole.addAgent` (owner only)
    public entry fun add_agent(caller: &signer, object: address, agent: address) acquires Ownable, AgentRole {
        assert_owner(caller, object);
        add_agent_internal(object, agent);
    }

    /// `AgentRole.removeAgent` (owner only)
    public entry fun remove_agent(caller: &signer, object: address, agent: address) acquires Ownable, AgentRole {
        assert_owner(caller, object);
        remove_agent_internal(object, agent);
    }

    /// Used by `IdentityRegistryStorage.bindIdentityRegistry` which calls `addAgent` internally.
    public(package) fun add_agent_internal(object: address, agent: address) acquires AgentRole {
        assert!(agent != @0x0, E_ZERO_ADDRESS);
        assert!(exists<AgentRole>(object), E_NO_AGENT_ROLE);
        let roles = &mut AgentRole[object];
        assert!(!roles.agents.contains(agent), E_ALREADY_AGENT);
        roles.agents.add(agent, true);
        event::emit(AgentAdded { object, agent });
    }

    public(package) fun remove_agent_internal(object: address, agent: address) acquires AgentRole {
        assert!(agent != @0x0, E_ZERO_ADDRESS);
        assert!(exists<AgentRole>(object), E_NO_AGENT_ROLE);
        let roles = &mut AgentRole[object];
        assert!(roles.agents.contains(agent), E_NOT_AN_AGENT);
        roles.agents.remove(agent);
        event::emit(AgentRemoved { object, agent });
    }

    #[view]
    public fun is_agent(object: address, account: address): bool acquires AgentRole {
        exists<AgentRole>(object) && AgentRole[object].agents.contains(account)
    }

    public fun assert_agent(caller: &signer, object: address) acquires AgentRole {
        assert!(is_agent(object, signer::address_of(caller)), E_NOT_AGENT);
    }
}
