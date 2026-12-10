// SPDX-FileCopyrightText: © 2026 Dai Foundation <www.daifoundation.org>
// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity ^0.8.16;

import {stdStorage, StdStorage} from "forge-std/Test.sol";
import {DssInstance, DssTest, MCD} from "dss-test/DssTest.sol";

import {LineWipeSpellV2} from "./LineWipeSpellV2.sol";

interface IlkRegistryForLineWipe {
    function list() external view returns (bytes32[] memory);
}

interface LineMomForLineWipe {
    function ilks(bytes32 ilk) external view returns (uint256);
}

contract LineWipeSpellV2IntegrationTest is DssTest {
    using stdStorage for StdStorage;

    address internal constant CHAINLOG = 0xdA0Ab1e0017DEbCd72Be8599041a2aa3bA7e740F;

    DssInstance internal dss;
    address internal chief;

    function setUp() public {
        vm.createSelectFork("mainnet");
        dss = MCD.loadFromChainlog(CHAINLOG);
        MCD.giveAdminAccess(dss);
        chief = dss.chainlog.getAddress("MCD_ADM");
        vm.makePersistent(chief);
    }

    function testLineWipeV2OnMainnet() public {
        LineWipeSpellV2 spell = _findApplicableSpell(dss.chainlog.getAddress("LINE_MOM"));
        stdstore.target(chief).sig("hat()").checked_write(address(spell));

        assertFalse(spell.done());
        spell.schedule();
        assertTrue(spell.done());
    }

    function _findApplicableSpell(address lineMom) internal returns (LineWipeSpellV2 spell) {
        address registry = dss.chainlog.getAddress("ILK_REGISTRY");
        bytes32[] memory ilks = IlkRegistryForLineWipe(registry).list();

        for (uint256 i; i < ilks.length; ++i) {
            if (LineMomForLineWipe(lineMom).ilks(ilks[i]) == 0) continue;
            spell = new LineWipeSpellV2(lineMom, ilks[i]);
            if (!spell.done()) return spell;
        }

        revert("LineWipeSpellV2IntegrationTest/no-applicable-ilk");
    }
}
