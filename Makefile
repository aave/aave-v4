# include .env file and export its env vars
# (-include to ignore error if it does not exist)
-include .env

# deps
update:; forge update

# Build & test
build  :; forge build --sizes
test   :; forge test -vvv

# Utilities
download :; cast etherscan-source --chain ${chain} -d src/etherscan/${chain}_${address} ${address}
git-diff :
	@mkdir -p diffs
	@npx prettier ${before} ${after} --write
	@printf '%s\n%s\n%s\n' "\`\`\`diff" "$$(git diff --no-index --diff-algorithm=patience --ignore-space-at-eol ${before} ${after})" "\`\`\`" > diffs/${out}.md

gas-report :; forge test --mp 'tests/gas/**'

# Coverage
coverage-base :; FOUNDRY_PROFILE=coverage forge coverage --report lcov --no-match-coverage "(scripts|tests|deployments|mocks)"
coverage-clean :; lcov --rc derive_function_end_line=0 --remove ./lcov.info -o ./lcov.info.p --ignore-errors inconsistent 'src/dependencies/*'
coverage-report :; genhtml ./lcov.info.p -o report --branch-coverage --rc derive_function_end_line=0 
coverage-badge :; coverage=$$(awk -F '[<>]' '/headerCovTableEntryHi/{print $3}' ./report/index.html | sed 's/[^0-9.]//g' | head -n 1); \
	wget -O ./report/coverage.svg "https://img.shields.io/badge/coverage-$${coverage}%25-brightgreen"
coverage :
	make coverage-base
	make coverage-clean
	make coverage-report
	make coverage-badge

# Deployment
# Step 1:Pre-deploy LiquidationLogic library (required before deploying spokes)
# `make deploy-precompile`
deploy-precompile :;
	FOUNDRY_PROFILE=${chain} forge clean && forge script scripts/LibraryPreCompile.s.sol \
	--rpc-url ${chain} --account ${account} --ffi \
	$(if ${dry},, --broadcast --verify) \

# Step 2: Deploy contracts + grant roles to deployer
# `make deploy-contracts`
deploy-contracts :;
	FOUNDRY_PROFILE=${chain} forge clean && forge script scripts/deploy/AaveV4DeployBatch.s.sol:AaveV4DeployBatchScript \
	--rpc-url ${chain} --account ${account} --slow \
	$(if ${dry},, --broadcast --verify) \

# Aave V4 on Tempo
# `make <target> account=<keystore>`, add `dry=1` to simulate, `args=--resume` to finish a run that stopped
# LiquidationLogic is not deployed: the Spoke is linked to the one already on Tempo
# The config engine libraries are linked at the addresses they have on the other markets, where
# tempo-config-engine deploys them
TEMPO_LIBRARIES = src/spoke/libraries/LiquidationLogic.sol:LiquidationLogic:0x818E84198224535FAeaEc1b583d3Ff6b812A5AF3,src/config-engine/libraries/TokenizationSpokeDeployer.sol:TokenizationSpokeDeployer:0xa5bAe1756fd1b621351263B50Ab8008Aed87b7F8,src/config-engine/libraries/HubEngine.sol:HubEngine:0x0Ef779E001e051213a9F1588e7Dc718107B5a473,src/config-engine/libraries/SpokeEngine.sol:SpokeEngine:0x9b11C37b8c8B7f4E74ccfA0EaE48681d773D4361,src/config-engine/libraries/AccessManagerEngine.sol:AccessManagerEngine:0x92a70cf5ca317952faF5668bAe525375acAf929e,src/config-engine/libraries/PositionManagerEngine.sol:PositionManagerEngine:0x4Be21eBEe6eFC3e9d81F52f04023A9E40b2A01a6
TEMPO_FORGE = FOUNDRY_LIBRARIES=${TEMPO_LIBRARIES} forge
TEMPO_DIR = scripts/markets/tempo
# $(1) script file, $(2) function signature
TEMPO_RUN = FOUNDRY_PROFILE=default ${TEMPO_FORGE} script ${TEMPO_DIR}/$(1) --sig '$(2)' \
	--rpc-url tempo --account ${account} --slow --legacy --gas-estimate-multiplier 105 \
	$(if ${dry},, --broadcast --verify --verifier sourcify --verifier-url https://contracts.tempo.xyz/) ${args}
# $(1) function signature, $(2) arguments
TEMPO_VERIFY = FOUNDRY_PROFILE=default ${TEMPO_FORGE} script ${TEMPO_DIR}/AaveV4VerifyTempo.s.sol --sig '$(1)' $(2) --rpc-url tempo

tempo-predict :; FOUNDRY_PROFILE=default ${TEMPO_FORGE} script ${TEMPO_DIR}/AaveV4DeployTempoMarket.s.sol --sig 'predict()' --rpc-url tempo

# One run per target, in order: no transaction of a run relies on an earlier transaction of the same run
tempo-deploy-run1 :; $(call TEMPO_RUN,AaveV4DeployTempoMarket.s.sol,run1())
tempo-deploy-run2 :; $(call TEMPO_RUN,AaveV4DeployTempoMarket.s.sol,run2())
tempo-deploy-run3 :; $(call TEMPO_RUN,AaveV4DeployTempoMarket.s.sol,run3())
tempo-deploy-run4 :; $(call TEMPO_RUN,AaveV4DeployTempoMarket.s.sol,run4())
tempo-config-engine :; $(call TEMPO_RUN,AaveV4DeployTempoConfigEngine.s.sol,run())
tempo-configure-run1 :; $(call TEMPO_RUN,AaveV4ConfigureTempo.s.sol,run1())
tempo-configure-run2 :; $(call TEMPO_RUN,AaveV4ConfigureTempo.s.sol,run2())
tempo-relinquish :; $(call TEMPO_RUN,AaveV4RelinquishTempo.s.sol,run())

# Read-only: each reverts on the first difference from the deploy inputs and config.json
# `make tempo-verify-deploy run=<1-4>`, `make tempo-verify-activation steward=<address>`
tempo-verify-deploy :; $(call TEMPO_VERIFY,afterDeployRun(uint8),${run})
tempo-verify-config-engine :; $(call TEMPO_VERIFY,afterConfigEngine())
tempo-verify-configure-run1 :; $(call TEMPO_VERIFY,afterConfigureRun1())
tempo-verify-configure :; $(call TEMPO_VERIFY,afterConfigure())
tempo-verify-relinquish :; $(call TEMPO_VERIFY,afterRelinquish())
tempo-verify-safe-round1 :; $(call TEMPO_VERIFY,afterSafeRound1())
tempo-verify-activation :; $(call TEMPO_VERIFY,afterActivation(address),${steward})
tempo-code-hashes :; $(call TEMPO_VERIFY,codeHashes())

# Regenerates the Security Council's first transaction from the predicted addresses
tempo-safe-round1 :
	FOUNDRY_PROFILE=default ${TEMPO_FORGE} script ${TEMPO_DIR}/AaveV4TempoSafeRound1.s.sol --rpc-url tempo
	cp output/reports/deployments/4217-tempo-safe-1-setup.json ${TEMPO_DIR}/docs/safe-1-setup.json

tempo-test :; FOUNDRY_PROFILE=markets ${TEMPO_FORGE} test --match-path '${TEMPO_DIR}/tests/*'
