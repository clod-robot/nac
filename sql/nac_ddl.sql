-- NAC 准入控制系统 DDL（MySQL 8，utf8mb4，无外键，关系通过业务字段维护）
-- 由 docker-compose 首次启动自动执行；手工执行：mysql -uroot -p < nac_ddl.sql

CREATE DATABASE IF NOT EXISTS nac DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE nac;

-- 管理用户
CREATE TABLE IF NOT EXISTS sys_user (
    id            BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
    username      VARCHAR(64)  NOT NULL COMMENT '登录账号',
    password_hash VARCHAR(100) NOT NULL COMMENT 'BCrypt 密码哈希',
    real_name     VARCHAR(64)           DEFAULT NULL COMMENT '姓名',
    phone_cipher  VARCHAR(255)          DEFAULT NULL COMMENT '手机号 AES-256-GCM 密文',
    phone_blind   VARCHAR(64)           DEFAULT NULL COMMENT '手机号 HMAC-SHA256 盲索引（用于等值查询）',
    radius_password_cipher VARCHAR(255)  DEFAULT NULL COMMENT 'RADIUS 专用可逆口令 AES-256-GCM 密文（CHAP/PAP 校验需明文）',
    role_code     VARCHAR(32)  NOT NULL DEFAULT 'user' COMMENT '角色编码（业务字段，无外键）',
    dept          VARCHAR(64)           DEFAULT NULL COMMENT '归属部门',
    status        TINYINT      NOT NULL DEFAULT 1 COMMENT '状态 1启用 0禁用',
    terminal_limit INT         NOT NULL DEFAULT 5 COMMENT '终端数上限（每账号允许接入终端数）',
    auth_method   VARCHAR(16)  NOT NULL DEFAULT 'eap-tls' COMMENT '认证方式：portal / eap-tls',
    vlan_id       INT                  DEFAULT NULL COMMENT '账号下发VLAN(1-4094)，NULL/0表示跟随全局默认',
    create_time   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    update_time   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uk_username (username),
    KEY idx_phone_blind (phone_blind)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='管理用户';

-- 角色
CREATE TABLE IF NOT EXISTS sys_role (
    id          BIGINT      NOT NULL AUTO_INCREMENT,
    role_code   VARCHAR(32) NOT NULL COMMENT '角色编码',
    role_name   VARCHAR(64) NOT NULL COMMENT '角色名称',
    description VARCHAR(255)         DEFAULT NULL,
    PRIMARY KEY (id),
    UNIQUE KEY uk_role_code (role_code)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='角色';

-- 短信发送记录
CREATE TABLE IF NOT EXISTS sys_sms_record (
    id           BIGINT       NOT NULL AUTO_INCREMENT,
    phone_cipher VARCHAR(255) NOT NULL COMMENT '手机号密文',
    blind_index  VARCHAR(64)  NOT NULL COMMENT '手机号 HMAC-SHA256 盲索引',
    provider     VARCHAR(16)           DEFAULT NULL COMMENT '网关 aliyun/tencent/huawei/mock',
    biz_type     VARCHAR(32)           DEFAULT NULL COMMENT '业务类型',
    status       TINYINT      NOT NULL DEFAULT 0 COMMENT '0待发 1成功 2失败',
    error_msg    VARCHAR(255)          DEFAULT NULL,
    ip           VARCHAR(64)           DEFAULT NULL,
    create_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_blind_time (blind_index, create_time)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='短信发送记录';

-- 操作日志
CREATE TABLE IF NOT EXISTS sys_log (
    id          BIGINT       NOT NULL AUTO_INCREMENT,
    operator    VARCHAR(64)           DEFAULT NULL,
    operator_id BIGINT                DEFAULT NULL,
    role        VARCHAR(32)           DEFAULT NULL,
    ip          VARCHAR(64)           DEFAULT NULL,
    method      VARCHAR(128)          DEFAULT NULL,
    operation   VARCHAR(255)          DEFAULT NULL,
    params      TEXT                  DEFAULT NULL COMMENT '参数（敏感字段已脱敏）',
    status      VARCHAR(32)           DEFAULT NULL,
    cost_ms     INT                   DEFAULT NULL,
    create_time DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_create_time (create_time)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='操作日志';

-- Portal 配置（key-value）
CREATE TABLE IF NOT EXISTS sys_portal_config (
    id           BIGINT       NOT NULL AUTO_INCREMENT,
    config_key   VARCHAR(64)  NOT NULL,
    config_value VARCHAR(255)          DEFAULT NULL,
    remark       VARCHAR(255)          DEFAULT NULL,
    update_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uk_config_key (config_key)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='Portal 配置';

-- 手机号查看审计
CREATE TABLE IF NOT EXISTS sys_phone_audit (
    id           BIGINT       NOT NULL AUTO_INCREMENT,
    operator     VARCHAR(64)           DEFAULT NULL,
    ip           VARCHAR(64)           DEFAULT NULL,
    phone_cipher VARCHAR(255)          DEFAULT NULL COMMENT '被查看的手机号密文',
    create_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='手机号查看审计';

-- 在线会话（预留，二期 RADIUS 计费驱动）
CREATE TABLE IF NOT EXISTS sys_online_session (
    id            BIGINT       NOT NULL AUTO_INCREMENT,
    acct_session_id VARCHAR(64) NOT NULL COMMENT '计费会话ID',
    username      VARCHAR(64)           DEFAULT NULL COMMENT '真实用户名',
    username_mask VARCHAR(64)           DEFAULT NULL COMMENT '脱敏用户名',
    mac           VARCHAR(32)           DEFAULT NULL,
    nas_ip        VARCHAR(64)           DEFAULT NULL,
    framed_ip     VARCHAR(64)           DEFAULT NULL,
    vlan_id       INT                   DEFAULT NULL,
    ssid          VARCHAR(32)           DEFAULT NULL COMMENT '无线SSID(Portal URL参数)',
    nas_name      VARCHAR(64)           DEFAULT NULL COMMENT 'NAS/AC设备名(Portal URL参数)',
    status        TINYINT      NOT NULL DEFAULT 1,
    start_time    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    update_time   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uk_session (acct_session_id),
    KEY idx_session_status_id (status, id),
    KEY idx_session_mac_status_id (mac, status, id),
    KEY idx_session_status_update (status, update_time),
    KEY idx_session_nas_status (nas_ip, status),
    KEY idx_session_framed_ip_status_id (framed_ip, status, id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='在线会话';

-- RADIUS 计费历史明细（等保审计留痕，append-only）
CREATE TABLE IF NOT EXISTS radius_acct_record (
    id              BIGINT       NOT NULL AUTO_INCREMENT,
    acct_session_id VARCHAR(64)           DEFAULT NULL COMMENT '计费会话ID',
    username_mask   VARCHAR(64)           DEFAULT NULL COMMENT '脱敏用户名',
    mac             VARCHAR(32)           DEFAULT NULL COMMENT '终端MAC',
    nas_ip          VARCHAR(64)           DEFAULT NULL COMMENT 'NAS设备IP',
    status_type     TINYINT               DEFAULT NULL COMMENT '1 Start 2 Stop 3 Interim',
    session_time    BIGINT                DEFAULT NULL COMMENT '会话时长(秒)',
    input_octets    BIGINT                DEFAULT NULL COMMENT '入方向字节',
    output_octets   BIGINT                DEFAULT NULL COMMENT '出方向字节',
    terminate_cause INT                   DEFAULT NULL COMMENT '计费终止原因',
    create_time     DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_session (acct_session_id),
    KEY idx_create_time (create_time)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='RADIUS 计费历史';

-- 认证日志（登录 / Portal / RADIUS 全量认证留痕，append-only，等保审计）
CREATE TABLE IF NOT EXISTS sys_auth_log (
    id          BIGINT       NOT NULL AUTO_INCREMENT,
    auth_type   VARCHAR(20)  NOT NULL COMMENT 'login/portal/radius/sms',
    username    VARCHAR(64)           DEFAULT NULL COMMENT '账号或脱敏账号',
    phone       VARCHAR(32)           DEFAULT NULL COMMENT '脱敏手机号',
    mac         VARCHAR(32)           DEFAULT NULL COMMENT '终端MAC',
    ip          VARCHAR(64)           DEFAULT NULL COMMENT '客户端IP',
    nas_ip      VARCHAR(64)           DEFAULT NULL COMMENT 'NAS设备IP',
    ssid        VARCHAR(32)           DEFAULT NULL COMMENT '无线SSID(Portal URL参数)',
    nas_name    VARCHAR(64)           DEFAULT NULL COMMENT 'NAS/AC设备名(Portal URL参数)',
    result      TINYINT      NOT NULL COMMENT '1成功 0失败',
    message     VARCHAR(255)          DEFAULT NULL COMMENT '结果说明',
    create_time DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_auth_type (auth_type),
    KEY idx_create_time (create_time),
    KEY idx_auth_log_mac_id (mac, id),
    KEY idx_auth_log_ip_id (ip, id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='认证日志';

-- NAS 设备台账：RADIUS 认证来源设备自动登记，统计认证成功/失败次数（等保审计留痕）
CREATE TABLE IF NOT EXISTS sys_nas (
    id            BIGINT       NOT NULL AUTO_INCREMENT,
    nas_ip        VARCHAR(64)  NOT NULL COMMENT 'NAS设备IP',
    nas_name      VARCHAR(64)           DEFAULT NULL COMMENT 'NAS设备名称（可编辑）',
    nas_identifier VARCHAR(128)         DEFAULT NULL COMMENT 'NAS-Identifier 属性',
    last_user     VARCHAR(64)           DEFAULT NULL COMMENT '最近认证账号（脱敏）',
    success_count BIGINT       NOT NULL DEFAULT 0 COMMENT '认证成功次数',
    fail_count    BIGINT       NOT NULL DEFAULT 0 COMMENT '认证失败次数',
    last_seen     DATETIME              DEFAULT NULL COMMENT '最近认证时间',
    create_time   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uk_nas_ip (nas_ip),
    KEY idx_last_seen (last_seen)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='NAS设备台账';

-- 终端软件基线策略：认证时要求终端运行指定软件（进程名 + 文件哈希防伪装）
CREATE TABLE IF NOT EXISTS sys_software_policy (
    id           BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
    name         VARCHAR(64)  NOT NULL COMMENT '软件显示名',
    process_name VARCHAR(128) NOT NULL COMMENT '进程名（不含路径，可带 .exe，匹配时忽略扩展名与大小写）',
    sha256       VARCHAR(64)           DEFAULT NULL COMMENT '可执行文件 SHA256（小写 hex，空=仅校验进程名）',
    match_mode   VARCHAR(16)  NOT NULL DEFAULT 'PROCESS' COMMENT 'PROCESS=仅进程名 / HASH=进程名+文件哈希',
    is_required  TINYINT      NOT NULL DEFAULT 1 COMMENT '1=必须满足 0=仅记录',
    enabled      TINYINT      NOT NULL DEFAULT 1 COMMENT '1=启用 0=禁用',
    check_mode   VARCHAR(16)  NOT NULL DEFAULT 'REALTIME' COMMENT 'REALTIME=每次心跳校验 / ONCE=认证时+首次心跳通过后不再校验',
    popup_title  VARCHAR(128)          DEFAULT NULL COMMENT '策略级弹窗标题（空=用全局模板）',
    popup_content VARCHAR(2000)        DEFAULT NULL COMMENT '策略级弹窗正文（空=用全局模板）',
    popup_action_text VARCHAR(64)      DEFAULT NULL COMMENT '弹窗按钮文案',
    popup_action_url VARCHAR(512)      DEFAULT NULL COMMENT '弹窗跳转地址',
    remark       VARCHAR(255)          DEFAULT NULL COMMENT '备注',
    create_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    update_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_enabled (enabled),
    KEY idx_process_name (process_name)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='终端软件基线策略';

-- 终端合规弹窗全局模板（策略级未覆盖时使用）
CREATE TABLE IF NOT EXISTS sys_popup_template (
    id           BIGINT        NOT NULL AUTO_INCREMENT,
    title        VARCHAR(128)  NOT NULL DEFAULT '终端安全合规提醒',
    content      VARCHAR(2000) NOT NULL DEFAULT '检测到您的终端未运行必需的安全软件：{software}。请开启后重试，或点击下方按钮获取安装指引。',
    action_text  VARCHAR(64)            DEFAULT '立即处理',
    action_url   VARCHAR(512)           DEFAULT NULL,
    delay_sec    INT           NOT NULL DEFAULT 30,
    allow_delay  TINYINT       NOT NULL DEFAULT 1,
    enabled      TINYINT       NOT NULL DEFAULT 1,
    update_time  DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='终端合规弹窗全局模板';

-- 隔离区/修复区下发配置（单行）
CREATE TABLE IF NOT EXISTS sys_isolation_config (
    id                     BIGINT       NOT NULL AUTO_INCREMENT,
    enabled                TINYINT      NOT NULL DEFAULT 0,
    mode                   VARCHAR(8)   NOT NULL DEFAULT 'ACL' COMMENT 'ACL=Filter-Id / VLAN=隔离VLAN',
    quarantine_acl         VARCHAR(64)           DEFAULT 'NAC-QUARANTINE',
    remediation_acl        VARCHAR(64)           DEFAULT 'NAC-REMEDIATION',
    quarantine_vlan        INT                   DEFAULT 300,
    remediation_vlan       INT                   DEFAULT 301,
    remediation_portal_url VARCHAR(512)           DEFAULT NULL,
    remediation_server_ips VARCHAR(512)           DEFAULT NULL,
    auto_release           TINYINT      NOT NULL DEFAULT 1,
    release_hold_minutes   INT          NOT NULL DEFAULT 30,
    update_time            DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='隔离区/修复区下发配置';

-- 终端隔离/修复区记录
CREATE TABLE IF NOT EXISTS sys_isolation_record (
    id              BIGINT       NOT NULL AUTO_INCREMENT,
    mac             VARCHAR(32)  NOT NULL,
    ip              VARCHAR(64)           DEFAULT NULL,
    username        VARCHAR(64)           DEFAULT NULL,
    nas_ip          VARCHAR(64)           DEFAULT NULL,
    zone            VARCHAR(16)  NOT NULL DEFAULT 'QUARANTINE' COMMENT 'QUARANTINE/REMEDIATION',
    status          VARCHAR(16)  NOT NULL DEFAULT 'ACTIVE' COMMENT 'ACTIVE/RELEASED',
    reason          VARCHAR(255)          DEFAULT NULL,
    missing_json    TEXT                  DEFAULT NULL,
    channel_type    VARCHAR(8)            DEFAULT NULL,
    channel_value   VARCHAR(64)           DEFAULT NULL,
    enter_time      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_check_time DATETIME              DEFAULT NULL,
    release_time    DATETIME              DEFAULT NULL,
    release_cause   VARCHAR(255)          DEFAULT NULL,
    PRIMARY KEY (id),
    KEY idx_mac (mac),
    KEY idx_status (status),
    KEY idx_enter_time (enter_time)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='终端隔离/修复区记录';

-- 补丁库
CREATE TABLE IF NOT EXISTS sys_patch_lib (
    id           BIGINT       NOT NULL AUTO_INCREMENT,
    name         VARCHAR(128) NOT NULL,
    version      VARCHAR(64)           DEFAULT NULL,
    os_type      VARCHAR(16)  NOT NULL DEFAULT 'WINDOWS',
    severity     VARCHAR(16)           DEFAULT NULL,
    sha256       VARCHAR(64)           DEFAULT NULL,
    file_url     VARCHAR(512)          DEFAULT NULL,
    install_cmd  VARCHAR(512)          DEFAULT NULL,
    silent_args  VARCHAR(255)          DEFAULT NULL,
    description  VARCHAR(500)          DEFAULT NULL,
    enabled      TINYINT      NOT NULL DEFAULT 1,
    publish_time DATETIME              DEFAULT NULL,
    create_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    update_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_enabled (enabled)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='补丁库';

-- 病毒库
CREATE TABLE IF NOT EXISTS sys_av_lib (
    id           BIGINT       NOT NULL AUTO_INCREMENT,
    name         VARCHAR(128) NOT NULL,
    vendor       VARCHAR(64)           DEFAULT NULL,
    version      VARCHAR(64)           DEFAULT NULL,
    sha256       VARCHAR(64)           DEFAULT NULL,
    file_url     VARCHAR(512)          DEFAULT NULL,
    install_cmd  VARCHAR(512)          DEFAULT NULL,
    silent_args  VARCHAR(255)          DEFAULT NULL,
    description  VARCHAR(500)          DEFAULT NULL,
    enabled      TINYINT      NOT NULL DEFAULT 1,
    publish_time DATETIME              DEFAULT NULL,
    create_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    update_time  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_enabled (enabled)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='病毒库';

-- 修复规则与任务
CREATE TABLE IF NOT EXISTS sys_remediation_rule (
    id            BIGINT       NOT NULL AUTO_INCREMENT,
    name          VARCHAR(128) NOT NULL,
    trigger_type  VARCHAR(32)  NOT NULL COMMENT 'SOFTWARE_MISSING/AV_OUTDATED/PATCH_MISSING',
    trigger_value VARCHAR(255)          DEFAULT NULL,
    action_type   VARCHAR(32)  NOT NULL COMMENT 'INSTALL_PATCH/UPDATE_AV/OPEN_URL',
    target_id     BIGINT                DEFAULT NULL,
    action_url    VARCHAR(512)          DEFAULT NULL,
    enabled       TINYINT      NOT NULL DEFAULT 1,
    create_time   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    update_time   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_enabled (enabled)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='修复规则';

CREATE TABLE IF NOT EXISTS sys_remediation_task (
    id          BIGINT       NOT NULL AUTO_INCREMENT,
    record_id   BIGINT                DEFAULT NULL,
    mac         VARCHAR(32)  NOT NULL,
    rule_id     BIGINT                DEFAULT NULL,
    lib_type    VARCHAR(16)  NOT NULL COMMENT 'PATCH/AV/URL',
    lib_id      BIGINT                DEFAULT NULL,
    title       VARCHAR(128)          DEFAULT NULL,
    action_type VARCHAR(32)           DEFAULT NULL,
    file_url    VARCHAR(512)          DEFAULT NULL,
    install_cmd VARCHAR(512)          DEFAULT NULL,
    status      VARCHAR(16)  NOT NULL DEFAULT 'PENDING',
    result_msg  VARCHAR(500)          DEFAULT NULL,
    create_time DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    update_time DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    finish_time DATETIME              DEFAULT NULL,
    PRIMARY KEY (id),
    KEY idx_mac (mac),
    KEY idx_record (record_id),
    KEY idx_status (status)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COMMENT ='修复任务';

INSERT INTO sys_popup_template (id, title, content, action_text, action_url, delay_sec, allow_delay, enabled)
SELECT 1, '终端安全合规提醒',
       '检测到您的终端未运行必需的安全软件：{software}。请开启后重试，或点击下方按钮获取安装指引。',
       '立即处理', NULL, 30, 1, 1
WHERE NOT EXISTS (SELECT 1 FROM sys_popup_template WHERE id = 1);

INSERT INTO sys_isolation_config (id, enabled, mode, quarantine_acl, remediation_acl, quarantine_vlan,
                                  remediation_vlan, remediation_portal_url, remediation_server_ips,
                                  auto_release, release_hold_minutes)
SELECT 1, 0, 'ACL', 'NAC-QUARANTINE', 'NAC-REMEDIATION', 300, 301, NULL, NULL, 1, 30
WHERE NOT EXISTS (SELECT 1 FROM sys_isolation_config WHERE id = 1);

-- 角色种子数据（admin 账号由 nac-auth 启动初始化器保证存在，密码 BCrypt）
INSERT INTO sys_role (role_code, role_name, description)
SELECT 'admin', '超级管理员', '系统管理员'
WHERE NOT EXISTS (SELECT 1 FROM sys_role WHERE role_code = 'admin');
INSERT INTO sys_role (role_code, role_name, description)
SELECT 'user', '普通用户', '只读用户'
WHERE NOT EXISTS (SELECT 1 FROM sys_role WHERE role_code = 'user');

-- Portal 默认配置
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'mabEnabled', 'true', '认证后放通开关'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'mabEnabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'visitorVlan', '100', '访客VLAN'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'visitorVlan');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'grantMinutes', '480', '授权时长(分钟)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'grantMinutes');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'phoneAuditEnabled', 'false', '手机号审查模式'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'phoneAuditEnabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'portalUrl', 'https://192.168.100.2', 'Portal访问地址(主机，WiFi用户认证入口)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'portalUrl');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'antiForgeryEnabled', 'false', '防伪推开关(防伪造重定向URL)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'antiForgeryEnabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'antiForgerySecret', '', '防伪推共享密码(与设备Portal服务器一致，sign=HMAC-SHA256(密码,ts|mac))'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'antiForgerySecret');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'portalV2Enabled', 'false', 'Portal v2.0协议开关(CMCC标准Portal协议UDP服务端)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'portalV2Enabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'portalV2Port', '2000', 'Portal v2.0 UDP监听端口'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'portalV2Port');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'portalV2Secret', '', 'Portal v2.0共享密钥(与NAS设备CHAP认证一致，开启后必填)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'portalV2Secret');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'portalProtocol', 'both', 'Portal协议版本(both=兼容v1/v2, v1, v2)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'portalProtocol');
-- Portal 页面定制（品牌视觉，非敏感，匿名公开接口可见）
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'siteName', '默认站点', '站点名称(1-32)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'siteName');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'title', '网络准入认证', '页面标题(1-32)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'title');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'notice', '欢迎', '公告栏(1-128)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'notice');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'logo', '', 'LOGO图片URL'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'logo');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'carousel', '', '轮播图片URL列表(逗号分隔)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'carousel');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'bgType', 'color', '背景类型(image=图片, color=纯色)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'bgType');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'bgImage', '', '背景图片URL'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'bgImage');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'bgColor', '#0b5cab', '背景纯色'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'bgColor');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'copyright', '', '版权信息(1-100)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'copyright');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'anonymousAuth', 'false', '免认证认证开关(true=开启)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'anonymousAuth');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'portalAuthType', 'sms', 'Portal 认证类型(sms=短信/account=账号/both=两者都支持)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'portalAuthType');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'buttonText', '登录', '认证按钮文字'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'buttonText');

-- Portal 协议配置：URL 参数名映射（对应设备侧 url-parameter；多别名用逗号分隔，取首个命中）
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamUserIp', 'wlanuserip,userip,uaddress', '终端IP参数名(如华为wlanuserip/H3C source-address)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamUserIp');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamUserMac', 'wlanusermac,mac,usermac,umac', '终端MAC参数名'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamUserMac');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamNasIp', 'wlanacip,nasip,acip,gw_address', 'NAS/AC设备IP参数名'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamNasIp');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamSsid', 'ssid,wlanacssid', '无线SSID参数名'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamSsid');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamNasName', 'wlanacname,acname,nasname,gw_id', 'NAS/AC设备名称参数名'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamNasName');

-- URL 参数采集开关（false=停用该字段采集，但其参数名配置保留，可随时恢复）
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamUserIpEnabled', 'true', '终端IP参数采集开关(true/false)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamUserIpEnabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamUserMacEnabled', 'true', '终端MAC参数采集开关(true/false)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamUserMacEnabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamNasIpEnabled', 'true', 'NAS/AC设备IP参数采集开关(true/false)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamNasIpEnabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamSsidEnabled', 'true', '无线SSID参数采集开关(true/false)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamSsidEnabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'urlParamNasNameEnabled', 'true', 'NAS/AC设备名称参数采集开关(true/false)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'urlParamNasNameEnabled');

-- 终端软件基线（认证策略）：默认关闭，需管理员配置策略后显式开启
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'softwareBaselineEnabled', 'false', '终端软件基线认证开关(true=必须运行指定软件才能认证)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'softwareBaselineEnabled');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'softwareBaselineMode', 'ANY', '软件基线判定模式(ANY=任一满足/ALL=全部满足)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'softwareBaselineMode');
INSERT INTO sys_portal_config (config_key, config_value, remark)
SELECT 'softwareBaselineSecret', 'SWA-K9x7Qp2Lm4Vt8Zs1Rb6Nw3Hd5Jc0FgYa', '软件基线共享密钥(HMAC-SHA256，需与客户端内置一致)'
WHERE NOT EXISTS (SELECT 1 FROM sys_portal_config WHERE config_key = 'softwareBaselineSecret');

-- 在线会话查询索引：兼容已有数据库重复执行本脚本
DROP PROCEDURE IF EXISTS upgrade_online_session_indexes;
DELIMITER $$
CREATE PROCEDURE upgrade_online_session_indexes()
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sys_online_session'
                     AND INDEX_NAME = 'idx_session_status_id') THEN
        ALTER TABLE sys_online_session ADD INDEX idx_session_status_id (status, id);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sys_online_session'
                     AND INDEX_NAME = 'idx_session_mac_status_id') THEN
        ALTER TABLE sys_online_session ADD INDEX idx_session_mac_status_id (mac, status, id);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sys_online_session'
                     AND INDEX_NAME = 'idx_session_status_update') THEN
        ALTER TABLE sys_online_session ADD INDEX idx_session_status_update (status, update_time);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sys_online_session'
                     AND INDEX_NAME = 'idx_session_nas_status') THEN
        ALTER TABLE sys_online_session ADD INDEX idx_session_nas_status (nas_ip, status);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sys_online_session'
                     AND INDEX_NAME = 'idx_session_framed_ip_status_id') THEN
        ALTER TABLE sys_online_session ADD INDEX idx_session_framed_ip_status_id (framed_ip, status, id);
    END IF;
END$$
DELIMITER ;
CALL upgrade_online_session_indexes();
DROP PROCEDURE IF EXISTS upgrade_online_session_indexes;

-- MAC/IP 精确检索索引：兼容已有数据库重复执行本脚本
DROP PROCEDURE IF EXISTS upgrade_auth_log_indexes;
DELIMITER $$
CREATE PROCEDURE upgrade_auth_log_indexes()
BEGIN
    IF NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sys_auth_log'
                     AND INDEX_NAME = 'idx_auth_log_mac_id') THEN
        ALTER TABLE sys_auth_log ADD INDEX idx_auth_log_mac_id (mac, id);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM information_schema.STATISTICS
                   WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'sys_auth_log'
                     AND INDEX_NAME = 'idx_auth_log_ip_id') THEN
        ALTER TABLE sys_auth_log ADD INDEX idx_auth_log_ip_id (ip, id);
    END IF;
END$$
DELIMITER ;
CALL upgrade_auth_log_indexes();
DROP PROCEDURE IF EXISTS upgrade_auth_log_indexes;



