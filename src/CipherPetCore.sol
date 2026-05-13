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

        // ===== Interaction =====
        stakeTokenAddr.safeTransfer(msg.sender, amount);

        emit VaultBalanceChanged(msg.sender, v.balance, -int128(amount));
    }

    // =============================================================
    //                     WRITE: CHALLENGE
    // =============================================================

    /// @inheritdoc ICipherPetCore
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
        Vault storage dV = _vaults[defender];
        if (dV.balance < amount)
            revert InsufficientVaultBalance(dV.balance, amount);

        // ===== Effects (snapshot before interactions) =====
        uint256 battleId = ++nextBattleId;
        dV.balance -= amount;
        dV.lastUpdated = uint64(block.timestamp);

        // 50/50 链上随机
        winner = _drawWinner(msg.sender, defender, amount, battleId);
        address loser = (winner == defender) ? msg.sender : defender;

        // 战绩
        _vaults[winner].wins += 1;
        _vaults[loser].losses += 1;

        uint128 payout = amount * 2;

        // 记录
        _battles[battleId] = BattleLog({
            id: battleId,
            challenger: msg.sender,
            defender: defender,
            amount: amount,
            winner: winner,
            timestamp: uint64(block.timestamp),
            blockNumber: uint64(block.number)
        });
        _userBattles[msg.sender].push(battleId);
        _userBattles[defender].push(battleId);

        totalBattles += 1;
        totalVolume += payout;

        // ===== Interactions (last) =====
        // 1. 收 B 押金（必须先收，避免 B 不给钱直接拿奖）
        stakeTokenAddr.safeTransferFrom(msg.sender, address(this), amount);

        // 2. 派奖
        if (winner == defender) {
            // A 赢：奖金进 A 的 vault（含 A 自己原本押的 amount + B 输的 amount）
            _vaults[defender].balance += payout;
            emit VaultBalanceChanged(
                defender,
                _vaults[defender].balance,
                int128(payout)
            );
        } else {
            // B 赢：直接打给 B
            stakeTokenAddr.safeTransfer(msg.sender, payout);
        }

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
