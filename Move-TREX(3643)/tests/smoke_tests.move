#[test_only]
module trex::smoke_tests {
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::identity_registry as ir;

    #[test(fx = @aptos_framework)]
    fun suite_deploys(fx: &signer) {
        let st = h::deploy_funded(fx);
        assert!(ir::is_verified(h::ir(&st), h::alice()), 1);
        assert!(ir::is_verified(h::ir(&st), h::bob()), 2);
        assert!(!ir::is_verified(h::ir(&st), h::charlie()), 3);
        assert!(!ir::is_verified(h::ir(&st), h::david()), 4);
        assert!(token::balance_of(h::token(&st), h::alice()) == 1000, 5);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 300);
        assert!(token::balance_of(h::token(&st), h::bob()) == 800, 6);
    }
}
