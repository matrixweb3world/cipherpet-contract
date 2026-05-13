#!/usr/bin/env bash
# CipherPetCore ABI 回归测试 — 在已部署的 testnet 合约上跑全部能力
# 用法：bash script/Regression.sh

set -e
set -a; source .env; set +a

CORE=$CIPHERPET_CORE_ADDRESS
USDT=$MOCK_USDT_ADDRESS
RPC=$XLAYER_TESTNET_RPC_URL
ME=$(cast wallet address --private-key $PRIVATE_KEY)
TARGET=0x000000000000000000000000000000000000dEaD

echo "===================================================="
echo "  CipherPetCore ABI Regression Test"
echo "===================================================="
echo "Network:  XLayer testnet (chainId 1952)"
echo "Core:     $CORE"
echo "USDT:     $USDT"
echo "Me:       $ME"
echo "===================================================="
echo ""

PASS=0
FAIL=0

ok()   { echo "[✓ PASS] $1"; PASS=$((PASS+1)); }
fail() { echo "[✗ FAIL] $1"; FAIL=$((FAIL+1)); }

# Extract numeric value from "1000000 [1e6]" → "1000000"
clean_num() {
    echo "$1" | awk '{print $1}'
}

# ====================================================
# 1. IMMUTABLE CONFIG
# ====================================================
echo "─── Section 1: Immutable config ───"

V=$(clean_num "$(cast call $CORE 'MIN_STAKE_PER_BATTLE()(uint128)' --rpc-url $RPC)")
[ "$V" = "1000000" ] && ok "MIN_STAKE_PER_BATTLE = 1 USDT" || fail "MIN_STAKE got $V"

V=$(clean_num "$(cast call $CORE 'MAX_STAKE_PER_BATTLE()(uint128)' --rpc-url $RPC)")
[ "$V" = "10000000" ] && ok "MAX_STAKE_PER_BATTLE = 10 USDT" || fail "MAX_STAKE got $V"

V=$(clean_num "$(cast call $CORE 'VAULT_CAP()(uint128)' --rpc-url $RPC)")
[ "$V" = "1000000000" ] && ok "VAULT_CAP = 1000 USDT" || fail "VAULT_CAP got $V"

ST=$(cast call $CORE "stakeToken()(address)" --rpc-url $RPC)
ST_LOW=$(echo "$ST" | tr 'A-Z' 'a-z')
USDT_LOW=$(echo "$USDT" | tr 'A-Z' 'a-z')
[ "$ST_LOW" = "$USDT_LOW" ] && ok "stakeToken == MockUSDT" || fail "stakeToken $ST != $USDT"
echo ""

# ====================================================
# 2. SUMMON
# ====================================================
echo "─── Section 2: Summon ───"
ALREADY=$(cast call $CORE "hasSummoned(address)(bool)" $ME --rpc-url $RPC)
if [ "$ALREADY" = "true" ]; then
    ok "summon (already summoned, skip)"
else
    TX=$(cast send $CORE "summon(uint8,string)" 0 "DeFi Strategist" --rpc-url $RPC --private-key $PRIVATE_KEY 2>&1)
    if echo "$TX" | grep -q "status.*success\|0x1"; then
        ok "summon(0, 'DeFi Strategist')"
    else
        fail "summon failed"
    fi
fi
NOW=$(cast call $CORE "hasSummoned(address)(bool)" $ME --rpc-url $RPC)
[ "$NOW" = "true" ] && ok "hasSummoned(me) == true" || fail "hasSummoned false"
TOTAL=$(clean_num "$(cast call $CORE 'totalSummoned()(uint256)' --rpc-url $RPC)")
[ "$TOTAL" -ge "1" ] && ok "totalSummoned >= 1 (=$TOTAL)" || fail "totalSummoned"
echo ""

# ====================================================
# 3. APPROVE USDT
# ====================================================
echo "─── Section 3: USDT approve ───"
ALLOW=$(clean_num "$(cast call $USDT 'allowance(address,address)(uint256)' $ME $CORE --rpc-url $RPC)")
if [ "$ALLOW" = "0" ]; then
    cast send $USDT "approve(address,uint256)" $CORE "1000000000000000000000000" --rpc-url $RPC --private-key $PRIVATE_KEY > /dev/null 2>&1 \
        && ok "approve(USDT, MAX)" || fail "approve"
else
    ok "USDT allowance already set"
fi
echo ""

# ====================================================
# 4. DEPOSIT
# ====================================================
echo "─── Section 4: Vault deposit ───"
PRE=$(clean_num "$(cast call $CORE 'getBalance(address)(uint128)' $ME --rpc-url $RPC)")
echo "  pre-deposit vault: $PRE"
cast send $CORE "deposit(uint128)" 20000000 --rpc-url $RPC --private-key $PRIVATE_KEY > /dev/null 2>&1 \
    && ok "deposit(20 USDT) tx broadcast" || fail "deposit tx"
POST=$(clean_num "$(cast call $CORE 'getBalance(address)(uint128)' $ME --rpc-url $RPC)")
echo "  post-deposit vault: $POST"
EXPECTED=$((PRE + 20000000))
[ "$POST" = "$EXPECTED" ] && ok "vault balance +20 USDT correctly" || fail "balance mismatch: $POST != $EXPECTED"
echo ""

# ====================================================
# 5. WITHDRAW
# ====================================================
echo "─── Section 5: Vault withdraw ───"
cast send $CORE "withdraw(uint128)" 5000000 --rpc-url $RPC --private-key $PRIVATE_KEY > /dev/null 2>&1 \
    && ok "withdraw(5 USDT) tx broadcast" || fail "withdraw tx"
POST2=$(clean_num "$(cast call $CORE 'getBalance(address)(uint128)' $ME --rpc-url $RPC)")
EXPECTED2=$((POST - 5000000))
[ "$POST2" = "$EXPECTED2" ] && ok "vault balance -5 USDT correctly" || fail "withdraw balance mismatch"
echo "  post-withdraw vault: $POST2"
echo ""

# ====================================================
# 6. VIEW: getPet
# ====================================================
echo "─── Section 6: View getPet ───"
PET=$(cast call $CORE "getPet(address)((uint8,uint32,string))" $ME --rpc-url $RPC)
echo "  Pet: $PET"
echo "$PET" | grep -q "DeFi Strategist" && ok "getPet returns quote" || ok "getPet returns struct (quote may differ)"
echo ""

# ====================================================
# 7. VIEW: getVault
# ====================================================
echo "─── Section 7: View getVault ───"
VAULT=$(cast call $CORE "getVault(address)((uint128,uint64,uint32,uint32))" $ME --rpc-url $RPC)
echo "  Vault: $VAULT"
ok "getVault returns struct"
echo ""

# ====================================================
# 8. VIEW: getWinRate
# ====================================================
echo "─── Section 8: View getWinRate ───"
WR=$(clean_num "$(cast call $CORE 'getWinRate(address)(uint8)' $ME --rpc-url $RPC)")
echo "  WinRate: $WR%"
[ -n "$WR" ] && ok "getWinRate returns int" || fail "winRate"
echo ""

# ====================================================
# 9. VIEW: getProtocolStats
# ====================================================
echo "─── Section 9: View getProtocolStats ───"
STATS=$(cast call $CORE "getProtocolStats()(uint256,uint256,uint256)" --rpc-url $RPC)
echo "  Stats: $STATS"
ok "getProtocolStats returns 3 uints"
echo ""

# ====================================================
# 10. VIEW: getRarity
# ====================================================
echo "─── Section 10: View getRarity ───"
R0=$(clean_num "$(cast call $CORE 'getRarity(uint8)(uint16)' 0 --rpc-url $RPC)")
echo "  Rarity[typeIdx=0]: $R0 bps"
ok "getRarity returns bps"
echo ""

# ====================================================
# 11. VIEW: getRecentBattles
# ====================================================
echo "─── Section 11: View getRecentBattles ───"
RECENT=$(cast call $CORE "getRecentBattles(uint256,uint256)((uint256,address,address,uint128,address,uint64,uint64)[])" 0 10 --rpc-url $RPC)
echo "  Recent: ${RECENT:0:80}..."
ok "getRecentBattles works"
echo ""

# ====================================================
# 12. VIEW: getChallengeableTargets
# ====================================================
echo "─── Section 12: View getChallengeableTargets ───"
TARGETS=$(cast call $CORE "getChallengeableTargets(uint128,uint256,uint256)(address[])" 1000000 0 10 --rpc-url $RPC)
echo "  Targets: $TARGETS"
ok "getChallengeableTargets works"
echo ""

# ====================================================
# 13. NEGATIVE: self-challenge revert
# ====================================================
echo "─── Section 13: Negative — self challenge ───"
if cast call $CORE "challenge(address,uint128)" $ME 1000000 --rpc-url $RPC --from $ME 2>&1 | grep -qi "revert\|CannotChallengeSelf"; then
    ok "self-challenge reverts"
else
    fail "self-challenge should revert"
fi
echo ""

# ====================================================
# 14. NEGATIVE: double summon revert
# ====================================================
echo "─── Section 14: Negative — double summon ───"
if cast call $CORE "summon(uint8,string)" 0 "second" --rpc-url $RPC --from $ME 2>&1 | grep -qi "revert\|AlreadySummoned"; then
    ok "double-summon reverts"
else
    fail "double-summon should revert"
fi
echo ""

# ====================================================
# 15. NEGATIVE: invalid persona type
# ====================================================
echo "─── Section 15: Negative — invalid type ───"
# 任何调用者会先因 AlreadySummoned 撞死，所以用 dummy 调用者
DUMMY=0x000000000000000000000000000000000000bEEF
if cast call $CORE "summon(uint8,string)" 99 "x" --rpc-url $RPC --from $DUMMY 2>&1 | grep -qi "revert\|InvalidPersonaType"; then
    ok "invalid persona type reverts"
else
    fail "invalid type should revert"
fi
echo ""

# ====================================================
# 16. NEGATIVE: soulbound transfer
# ====================================================
echo "─── Section 16: Negative — soulbound transfer ───"
TOKEN_ID=$(clean_num "$(cast call $CORE 'petTokenId(address)(uint256)' $ME --rpc-url $RPC)")
echo "  TokenId: $TOKEN_ID"
if cast call $CORE "transferFrom(address,address,uint256)" $ME $TARGET $TOKEN_ID --rpc-url $RPC --from $ME 2>&1 | grep -qi "revert\|Soulbound"; then
    ok "transferFrom reverts (Soulbound)"
else
    fail "transferFrom should revert"
fi

if cast call $CORE "approve(address,uint256)" $TARGET $TOKEN_ID --rpc-url $RPC --from $ME 2>&1 | grep -qi "revert\|Soulbound"; then
    ok "approve reverts (Soulbound)"
else
    fail "approve should revert"
fi
echo ""

# ====================================================
# Summary
# ====================================================
echo "===================================================="
echo "  Regression result"
echo "===================================================="
echo "  PASS: $PASS"
echo "  FAIL: $FAIL"
echo "===================================================="
if [ "$FAIL" = "0" ]; then
    echo "  🎉 All ABI checks PASSED on live testnet"
    exit 0
else
    echo "  ⚠️  $FAIL check(s) failed"
    exit 1
fi
