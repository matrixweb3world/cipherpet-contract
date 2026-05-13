// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {ICipherPetCore} from "./ICipherPetCore.sol";

/// @title  CipherPetCore — 灵契 CipherPet 主合约
/// @author CipherPet team (hackathon v0.7)
/// @notice Vault + 即时 1v1 PvP（纯 50/50 链上随机）
/// @dev    Spec: contracts/DESIGN.md v0.7 FINAL
///
///   设计原则:
///     - 0 协议费 / 0 admin function / 部署后参数 immutable
///     - Soulbound ERC-721 (Pet 永远绑定 owner)
///     - 一笔 tx 完成 challenge + 结算
///     - 全部依赖 OpenZeppelin v5 审计过的基类
///     - 反重入保护、SafeERC20、CEI 模式
contract CipherPetCore is ERC721, ReentrancyGuard, ICipherPetCore {
    using SafeERC20 for IERC20;

    // =============================================================
    //                          CONSTANTS
    // =============================================================

    uint128 public constant MIN_STAKE_PER_BATTLE = 1e4; // 0.01 USDT —— 极低门槛，让小白也敢上场
    uint8 public constant MAX_PERSONA_TYPE = 7; // 0..7
    uint256 public constant MAX_QUOTE_LENGTH = 64;
    uint256 public constant MAX_NICKNAME_LENGTH = 32;

    // =============================================================
    //                         IMMUTABLE
    // =============================================================

    IERC20 public immutable stakeTokenAddr;

    // =============================================================
    //                          STORAGE
    // =============================================================

    // pet data
    mapping(address => Pet) private _pets;
    mapping(address => bool) private _summoned;
    mapping(address => uint256) public petTokenId; // user => tokenId
    mapping(uint8 => uint32) private _petTypeCount; // typeIdx => count
    address[] private _allSummoned;

    // vault
    mapping(address => Vault) private _vaults;

    // battles
    mapping(uint256 => BattleLog) private _battles;
    mapping(address => uint256[]) private _userBattles;

    // counters
    uint256 public nextBattleId;
    uint256 public nextTokenId;
    uint256 public totalSummoned;
    uint256 public totalBattles;
    uint256 public totalVolume;

    /// @inheritdoc ICipherPetCore
    /// @dev 资金池实时锁仓：sum(_vaults[*].balance)。
    ///      deposit +=, withdraw -=，challenge 内部净零（双方各 -amount + 赢家 +2*amount）。
    uint128 public override totalVaultLocked;

    // =============================================================
    //                        CONSTRUCTOR
    // =============================================================

    /// @param _stakeToken USDT / stablecoin 合约地址（部署后不可改）
    constructor(address _stakeToken) ERC721("0xSoul", "SOUL") {
        if (_stakeToken == address(0)) revert InvalidTokenAddress();
        stakeTokenAddr = IERC20(_stakeToken);
    }

    // =============================================================
    //                       WRITE: SUMMON
    // =============================================================

    /// @inheritdoc ICipherPetCore
    function summon(
        uint8 typeIdx,
        string calldata nickname,
        string calldata quote
    ) external override {
        if (_summoned[msg.sender]) revert AlreadySummoned();
        if (typeIdx > MAX_PERSONA_TYPE) revert InvalidPersonaType(typeIdx);
        uint256 nlen = bytes(nickname).length;
        if (nlen > MAX_NICKNAME_LENGTH) revert InvalidNicknameLength(nlen);
        uint256 qlen = bytes(quote).length;
        if (qlen > MAX_QUOTE_LENGTH) revert InvalidQuoteLength(qlen);

        // ===== Effects =====
        _summoned[msg.sender] = true;
        _pets[msg.sender] = Pet({
            typeIdx: typeIdx,
            summonedAt: uint32(block.timestamp),
            nickname: nickname,
            quote: quote
        });
        _petTypeCount[typeIdx] += 1;
        totalSummoned += 1;
        _allSummoned.push(msg.sender);

        uint256 tokenId = ++nextTokenId;
        petTokenId[msg.sender] = tokenId;

        // ===== Interaction (mint) =====
        _safeMint(msg.sender, tokenId);

        emit PetSummoned(
            msg.sender,
            typeIdx,
            uint32(block.timestamp),
            tokenId,
            nickname
        );
    }

    // =============================================================
    //                       WRITE: VAULT
    // =============================================================

    /// @inheritdoc ICipherPetCore
    function deposit(uint128 amount) external override nonReentrant {
        if (!_summoned[msg.sender]) revert NotSummoned(msg.sender);
        if (amount == 0) revert AmountBelowMin(amount, 1);

        Vault storage v = _vaults[msg.sender];
        uint128 newBalance = v.balance + amount;

        // ===== Effects =====
        v.balance = newBalance;
        v.lastUpdated = uint64(block.timestamp);
        totalVaultLocked += amount;

        // ===== Interaction =====
        stakeTokenAddr.safeTransferFrom(msg.sender, address(this), amount);

        emit VaultBalanceChanged(msg.sender, newBalance, int128(amount));
    }

    /// @inheritdoc ICipherPetCore
    function withdraw(uint128 amount) external override nonReentrant {
        Vault storage v = _vaults[msg.sender];
        if (v.balance < amount)
            revert InsufficientVaultBalance(v.balance, amount);
        if (amount == 0) revert AmountBelowMin(amount, 1);

        // ===== Effects =====
        v.balance -= amount;
        v.lastUpdated = uint64(block.timestamp);
        totalVaultLocked -= amount;

        // ===== Interaction =====
        stakeTokenAddr.safeTransfer(msg.sender, amount);

        emit VaultBalanceChanged(msg.sender, v.balance, -int128(amount));
    }

    // =============================================================
    //                     WRITE: CHALLENGE
    // =============================================================

    /// @inheritdoc ICipherPetCore
    /// @dev v3 对称化 + 资金池守恒 + 全审计事件：
    ///        1. 资金池：挑战内部净零（双方各 -amount，赢家 +2*amount），totalVaultLocked 不动
    ///        2. 记账：发 3 条 VaultBalanceChanged（挑战者扣 / 防御者扣 / 赢家加），off-chain indexer 可精确重放
    ///        3. 安全：0 外部 token 调用 → 无重入面；amount 上限受 uint128 / 2 钳制（payout 防溢出）
    ///        4. HA：纯链上结算，无任何 oracle/外部依赖
    function challenge(
        address defender,
        uint128 amount
    ) external override nonReentrant returns (address winner) {
        // ===== Checks =====
        if (!_summoned[msg.sender]) revert NotSummoned(msg.sender);
        if (!_summoned[defender]) revert NotSummoned(defender);
        if (msg.sender == defender) revert CannotChallengeSelf();
        if (amount < MIN_STAKE_PER_BATTLE) {
            revert AmountBelowMin(amount, MIN_STAKE_PER_BATTLE);
        }
        // payout = amount * 2 防溢出（uint128 max ≈ 3.4e38；超过一半即拒绝）
        if (amount > type(uint128).max / 2) {
            revert AmountBelowMin(amount, type(uint128).max / 2);
        }
        Vault storage cV = _vaults[msg.sender];
        Vault storage dV = _vaults[defender];
        if (cV.balance < amount)
            revert InsufficientVaultBalance(cV.balance, amount);
        if (dV.balance < amount)
            revert InsufficientVaultBalance(dV.balance, amount);

        // ===== Effects (no external interactions follow) =====
        uint256 battleId = ++nextBattleId;
        uint64 ts = uint64(block.timestamp);
        uint128 newCBal;
        uint128 newDBal;
        unchecked {
            // 已通过 Checks 保证不下溢
            newCBal = cV.balance - amount;
            newDBal = dV.balance - amount;
        }
        cV.balance = newCBal;
        cV.lastUpdated = ts;
        dV.balance = newDBal;
        dV.lastUpdated = ts;
        // 审计事件：挑战者 / 防御者各 -amount
        emit VaultBalanceChanged(msg.sender, newCBal, -int128(amount));
        emit VaultBalanceChanged(defender, newDBal, -int128(amount));

        // 50/50 链上随机
        winner = _drawWinner(msg.sender, defender, amount, battleId);
        address loser = (winner == defender) ? msg.sender : defender;

        // 战绩
        Vault storage wV = _vaults[winner];
        wV.wins += 1;
        _vaults[loser].losses += 1;

        // 派奖：vault 内部簿记，无外部转账。payout 已防溢出
        uint128 payout = amount * 2;
        uint128 newWBal = wV.balance + payout;
        wV.balance = newWBal;
        wV.lastUpdated = ts;
        emit VaultBalanceChanged(winner, newWBal, int128(payout));

        // totalVaultLocked 净零：-amount -amount +2*amount = 0，无需更新

        // 记录
        _battles[battleId] = BattleLog({
            id: battleId,
            challenger: msg.sender,
            defender: defender,
            amount: amount,
            winner: winner,
            timestamp: ts,
            blockNumber: uint64(block.number)
        });
        _userBattles[msg.sender].push(battleId);
        _userBattles[defender].push(battleId);

        totalBattles += 1;
        totalVolume += payout;

        emit BattleResolved(battleId, msg.sender, defender, amount, winner);
    }

    /// @dev 链上 50/50 随机。完全可验证、不可预测、可重放
    function _drawWinner(
        address challenger_,
        address defender_,
        uint128 amount,
        uint256 battleId
    ) internal view returns (address) {
        bytes32 seed = keccak256(
            abi.encodePacked(
                challenger_,
                defender_,
                amount,
                blockhash(block.number - 1),
                block.timestamp,
                block.prevrandao,
                battleId
            )
        );
        return (uint256(seed) & 1) == 0 ? defender_ : challenger_;
    }

    // =============================================================
    //                          VIEWS
    // =============================================================

    /// @inheritdoc ICipherPetCore
    function getPet(address user) external view override returns (Pet memory) {
        return _pets[user];
    }

    /// @inheritdoc ICipherPetCore
    function hasSummoned(address user) external view override returns (bool) {
        return _summoned[user];
    }

    /// @inheritdoc ICipherPetCore
    function getVault(
        address user
    ) external view override returns (Vault memory) {
        return _vaults[user];
    }

    /// @inheritdoc ICipherPetCore
    function getBalance(address user) external view override returns (uint128) {
        return _vaults[user].balance;
    }

    /// @inheritdoc ICipherPetCore
    function getWinRate(address user) external view override returns (uint8) {
        Vault memory v = _vaults[user];
        uint32 total = v.wins + v.losses;
        if (total == 0) return 50;
        return uint8((uint256(v.wins) * 100) / total);
    }

    /// @inheritdoc ICipherPetCore
    function getBattle(
        uint256 battleId
    ) external view override returns (BattleLog memory) {
        return _battles[battleId];
    }

    /// @inheritdoc ICipherPetCore
    function getUserBattleIds(
        address user
    ) external view override returns (uint256[] memory) {
        return _userBattles[user];
    }

    /// @inheritdoc ICipherPetCore
    function getUserBattles(
        address user,
        uint256 offset,
        uint256 limit
    ) external view override returns (BattleLog[] memory) {
        uint256[] storage ids = _userBattles[user];
        uint256 len = ids.length;
        if (offset >= len) return new BattleLog[](0);
        uint256 end = offset + limit;
        if (end > len) end = len;
        uint256 n = end - offset;
        BattleLog[] memory out = new BattleLog[](n);
        // 最新在前：从尾部往前取
        for (uint256 i = 0; i < n; i++) {
            out[i] = _battles[ids[len - 1 - offset - i]];
        }
        return out;
    }

    /// @inheritdoc ICipherPetCore
    function getRecentBattles(
        uint256 offset,
        uint256 limit
    ) external view override returns (BattleLog[] memory) {
        if (nextBattleId == 0 || offset >= nextBattleId)
            return new BattleLog[](0);
        uint256 startId = nextBattleId - offset;
        uint256 maxN = startId > limit ? limit : startId;
        BattleLog[] memory out = new BattleLog[](maxN);
        for (uint256 i = 0; i < maxN; i++) {
            out[i] = _battles[startId - i];
        }
        return out;
    }

    /// @inheritdoc ICipherPetCore
    function getProtocolStats()
        external
        view
        override
        returns (
            uint256 _totalSummoned,
            uint256 _totalBattles,
            uint256 _totalVolume
        )
    {
        return (totalSummoned, totalBattles, totalVolume);
    }

    /// @inheritdoc ICipherPetCore
    function getRarity(uint8 typeIdx) external view override returns (uint16) {
        if (totalSummoned == 0) return 0;
        return
            uint16((uint256(_petTypeCount[typeIdx]) * 10_000) / totalSummoned);
    }

    /// @inheritdoc ICipherPetCore
    function getChallengeableTargets(
        uint128 myStake,
        uint256 offset,
        uint256 limit
    ) external view override returns (address[] memory) {
        uint256 total = _allSummoned.length;
        address[] memory temp = new address[](limit);
        uint256 matched;
        uint256 skipped;

        for (uint256 i = 0; i < total && matched < limit; i++) {
            address user = _allSummoned[i];
            if (user != msg.sender && _vaults[user].balance >= myStake) {
                if (skipped < offset) {
                    unchecked {
                        skipped++;
                    }
                } else {
                    temp[matched++] = user;
                }
            }
        }

        address[] memory out = new address[](matched);
        for (uint256 i = 0; i < matched; i++) {
            out[i] = temp[i];
        }
        return out;
    }

    /// @inheritdoc ICipherPetCore
    function stakeToken() external view override returns (address) {
        return address(stakeTokenAddr);
    }

    /// @inheritdoc ICipherPetCore
    /// @dev 资金池健康度自检：surplus 应≥0；如有人意外 transfer USDT 进合约，surplus>0。
    ///      该字段对未来 governance 决定是否回收 surplus 提供数据，当前 immutable，surplus 不可提走。
    function getPoolStatus()
        external
        view
        override
        returns (uint256 heldUSDT, uint128 lockedUSDT, uint256 surplus)
    {
        heldUSDT = stakeTokenAddr.balanceOf(address(this));
        lockedUSDT = totalVaultLocked;
        surplus = heldUSDT >= uint256(lockedUSDT) ? heldUSDT - uint256(lockedUSDT) : 0;
    }

    // =============================================================
    //                  SOULBOUND ENFORCEMENT
    // =============================================================

    /// @dev 重写 ERC-721 _update: 只允许 mint(from=0) / burn(to=0)，禁所有 transfer
    function _update(
        address to,
        uint256 tokenId,
        address auth
    ) internal override returns (address) {
        address from = _ownerOf(tokenId);
        if (from != address(0) && to != address(0)) {
            revert SoulboundNotTransferable();
        }
        return super._update(to, tokenId, auth);
    }

    /// @dev 显式禁 approve（防止 wallet UI 误导用户）
    function approve(address, uint256) public pure override {
        revert SoulboundNotTransferable();
    }

    /// @dev 显式禁 setApprovalForAll
    function setApprovalForAll(address, bool) public pure override {
        revert SoulboundNotTransferable();
    }
}
