// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {SpokeConfigurator} from 'src/spoke/SpokeConfigurator.sol';

contract MockSpokeConfiguratorInstance is SpokeConfigurator {
  bool public constant IS_TEST = true;

  uint64 public immutable SPOKE_CONFIGURATOR_REVISION;

  constructor(uint64 spokeConfiguratorRevision_) {
    SPOKE_CONFIGURATOR_REVISION = spokeConfiguratorRevision_;
    _disableInitializers();
  }

  function initialize(
    address authority
  ) external override reinitializer(SPOKE_CONFIGURATOR_REVISION) {
    require(authority != address(0), InvalidAddress());
    __AccessManaged_init(authority);
  }
}
