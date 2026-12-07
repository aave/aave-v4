// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {HubConfigurator} from 'src/hub/HubConfigurator.sol';

contract MockHubConfiguratorInstance is HubConfigurator {
  bool public constant IS_TEST = true;

  uint64 public immutable HUB_CONFIGURATOR_REVISION;

  constructor(uint64 hubConfiguratorRevision_) {
    HUB_CONFIGURATOR_REVISION = hubConfiguratorRevision_;
    _disableInitializers();
  }

  function initialize(
    address authority
  ) external override reinitializer(HUB_CONFIGURATOR_REVISION) {
    require(authority != address(0), InvalidAddress());
    __AccessManaged_init(authority);
  }
}
