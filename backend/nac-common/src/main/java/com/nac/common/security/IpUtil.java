package com.nac.common.security;

import jakarta.servlet.http.HttpServletRequest;

/**
 * 客户端 IP 解析与局域网判定。
 *
 * <p>解析顺序：X-Real-IP（由前置 Nginx 覆盖写入）→ X-Forwarded-For 最后一个地址（最近一跳）
 * → 连接对端地址。只取最近一跳可避免客户端伪造 XFF 首段绕过限制。</p>
 *
 * <p>局域网判定仅认可 RFC1918 私网地址（10/8、172.16/12、192.168/16）与 IPv6 ULA（fc00::/7）；
 * 回环、链路本地与公网地址一律视为非局域网，避免内网穿透（frpc 本地回环）被误判为内网登录。</p>
 */
public final class IpUtil {

    private IpUtil() {
    }

    public static String resolveClientIp(HttpServletRequest req) {
        if (req == null) return "";
        String real = trimToNull(req.getHeader("X-Real-IP"));
        if (real != null) return real;
        String xff = req.getHeader("X-Forwarded-For");
        if (xff != null && !xff.isBlank()) {
            String[] parts = xff.split(",");
            for (int i = parts.length - 1; i >= 0; i--) {
                String p = trimToNull(parts[i]);
                if (p != null) return p;
            }
        }
        return req.getRemoteAddr();
    }

    /** true=来源为局域网地址；回环、链路本地、公网与非法地址均返回 false。 */
    public static boolean isLan(String ip) {
        if (ip == null || ip.isBlank()) return false;
        String s = ip.trim();
        if (s.startsWith("::ffff:")) s = s.substring(7);
        if (s.startsWith("[") && s.endsWith("]")) s = s.substring(1, s.length() - 1);
        int zone = s.indexOf('%');
        if (zone > 0) s = s.substring(0, zone);
        if (s.isEmpty()) return false;
        return s.contains(":") ? isLanIpv6(s) : isLanIpv4(s);
    }

    private static boolean isLanIpv4(String s) {
        String[] p = s.split("\\.", -1);
        if (p.length != 4) return false;
        int[] o = new int[4];
        for (int i = 0; i < 4; i++) {
            try {
                o[i] = Integer.parseInt(p[i]);
            } catch (NumberFormatException e) {
                return false;
            }
            if (o[i] < 0 || o[i] > 255) return false;
        }
        if (o[0] == 10) return true;
        if (o[0] == 172 && o[1] >= 16 && o[1] <= 31) return true;
        return o[0] == 192 && o[1] == 168;
    }

    private static boolean isLanIpv6(String s) {
        String lower = s.toLowerCase();
        return lower.startsWith("fc") || lower.startsWith("fd");
    }

    private static String trimToNull(String v) {
        if (v == null) return null;
        String t = v.trim();
        return t.isEmpty() ? null : t;
    }
}
