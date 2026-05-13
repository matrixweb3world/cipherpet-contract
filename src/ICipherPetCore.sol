// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title  ICipherPetCore — 灵契 CipherPet 核心接口
/// @notice 对 DApp / Plugin / 第三方合约暴露的全部能力
/// @dev    v0.7 FINAL — 详见 contracts/DESIGN.md
interface ICipherPetCore {
    // =============================================================
    //                            TYPES
    // =============================================================

    struct Pet {
        uint8 typeIdx; // 0–7 Persona type
        uint32 summonedAt; // unix timestamp
        string nickname; // ≤ 32 byte display name (default: addr[0:6])
        string quote; // ≤ 64 char slogan
    }

    struct Vault {
        uint128 balance; // USDT (6 decimals)
        uint64 lastUpdated; // 上次变动时间
        uint32 wins; // 累计胜场（含主动 + 被动）
        uint32 losses; // 累计败场
    }

    struct BattleLog {
        uint256 id;
        address challenger;
        address defender;
        uint128 amount;
        address winner;
        uint64 timestamp;
        uint64 blockNumber;
    }

    // =============================================================
    //                            ERRORS
    // =============================================================

    error NotSummoned(address user);
    error AlreadySummoned();
    error InsufficientVaultBalance(uint128 has, uint128 want);
    error AmountBelowMin(uint128 amount, uint128 min);
    error CannotChallengeSelf();
    error InvalidPersonaType(uint8 typeIdx);
    error InvalidQuoteLength(uint256 length);
    error InvalidNicknameLength(uint256 length);
    error SoulboundNotTransferable();
    error InvalidTokenAddress();

    // =============================================================
    //                            EVENTS
    // =============================================================

    event PetSummoned(
        address indexed user,
        uint8 typeIdx,
        uint32 summonedAt,
        uint256 tokenId,
        string nickname
    );
    event VaultBalanceChanged(address indexed user, uint128 newBalance, int128 delta);
    event BattleResolved(
        uint256 indexed battleId,
        address indexed challenger,
        address indexed defender,
        uint128 amount,
        address winner
    );

    // =============================================================
    //                       WRITE FUNCTIONS
    // =============================================================

    /// @notice A1 — 召唤本人 Pet（每地址唯一一次，soulbound）
    /// @param typeIdx  Persona 类型索引（0–7）
    /// @param nickname 链上昵称（≤ 32 字节；可空，前端默认填地址前 6 位）
    /// @param quote    个人 slogan（≤ 64 字符）
    function summon(uint8 typeIdx, string calldata nickname, string calldata quote) external;

    /// @notice B1 — 把 USDT 存入 vault（首次需 approve token 合约）
    /// @param amount 存入数量（6 decimals）
    function deposit(uint128 amount) external;

    /// @notice B2 — 从 vault 取回 USDT
    /// @param amount 取出数量（≤ vault 余额）
    function withdraw(uint128 amount) external;

    /// @notice C1 — B 挑战 A，一笔 tx 完成押注 + 链上随机 + 结算
    /// @param defender A 的地址
    /// @param amount   押注金额（≤ A 的 vault 余额，且在 min/max 区间）
    /// @return winner  胜者地址（defender 或 msg.sender）
    function challenge(address defender, uint128 amount) external returns (address winner);

    // =============================================================
    //                       VIEW FUNCTIONS
    // =============================================================

    /// @notice A2 — 查询任意地址的 Pet 基本信息
    function getPet(address user) external view returns (Pet memory);

    /// @notice D3 — 是否已召唤
    function hasSummoned(address user) external view returns (bool);

    /// @notice B3 + B4 — 查询 vault 余额 + 战绩
    function getVault(address user) external view returns (Vault memory);

    /// @notice B3 — 单独查询余额（最常用，前端 polling）
    function getBalance(address user) external view returns (uint128);

    /// @notice C7 — 胜率百分比（0–100；无战绩返 50）
    function getWinRate(address user) external view returns (uint8 winRate);

    /// @notice C3 — 单条战斗记录
    function getBattle(uint256 battleId) external view returns (BattleLog memory);

    /// @notice C4 — 用户全部战斗 ID
    function getUserBattleIds(address user) external view returns (uint256[] memory);

    /// @notice C5 — 分页查询用户战斗历史（最新在前）
    function getUserBattles(address user, uint256 offset, uint256 limit)
        external
        view
        returns (BattleLog[] memory);

    /// @notice C6 — 全局最近战斗（最新在前）
    function getRecentBattles(uint256 offset, uint256 limit) external view returns (BattleLog[] memory);

    /// @notice D1 — 全协议聚合数据
    function getProtocolStats()
        external
        view
        returns (uint256 totalSummoned, uint256 totalBattles, uint256 totalVolume);

    /// @notice D2 — Persona 稀有度（占比 bps，10000 = 100%）
    function getRarity(uint8 typeIdx) external view returns (uint16);

    /// @notice C8 — 列出 vault 余额 ≥ myStake 的可挑战目标
    function getChallengeableTargets(uint128 myStake, uint256 offset, uint256 limit)
        external
        view
        returns (address[] memory targets);

    /// @notice D4 — 资金池实时健康度
    /// @return heldUSDT       合约链上 USDT 余额（含意外 transfer-in）
    /// @return totalVaultLocked 所有 vault 余额之和（合约欠用户的总数）
    /// @return surplus        heldUSDT - totalVaultLocked（≥ 0 时安全；>0 通常源于他人直接转账，可被任意人 rescue 是个 future 决策）
    function getPoolStatus()
        external
        view
        returns (uint256 heldUSDT, uint128 totalVaultLocked, uint256 surplus);

    /// @notice 资金池总锁仓（所有 vault 余额之和；O(1) 读取）
    function totalVaultLocked() external view returns (uint128);

    // =============================================================
    //                    IMMUTABLE CONFIG VIEW
    // =============================================================

    function MIN_STAKE_PER_BATTLE() external view returns (uint128);
    function stakeToken() external view returns (address);
}
