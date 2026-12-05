use crate::helpers::*;
use trex::interfaces::{IIdentityRegistryDispatcherTrait, ITokenDispatcherTrait};

#[test]
fn suite_deploys_and_transfers() {
    let s = deploy_funded();
    assert!(ir(s).is_verified(alice()));
    assert!(ir(s).is_verified(bob()));
    assert!(!ir(s).is_verified(charlie()));
    assert!(!ir(s).is_verified(david()));
    assert!(token(s).balance_of(alice()) == 1000);
    prank(s.token, alice());
    token(s).transfer(bob(), 300);
    assert!(token(s).balance_of(bob()) == 800);
}
