#!/usr/bin/env python3
"""构建内置风险名单（ThreatFeed）。

设计：
- 只把 URL / 域名的 SHA-256 前缀写进 App；原始链接永远不进包，扫到的链接也不会上传。
- 运行时用同样的规范化 + 哈希去查，所以名单更新只是替换数据文件。
- 6 字节前缀：30 万条时误报概率约万分之几，而一次误报只是多提示一句「谨慎打开」。

用法：
    python3 scripts/build_threat_feed.py            # 写成 App 内置资源
    python3 scripts/build_threat_feed.py --out DIR  # 写到指定目录（调试用）
"""
import argparse
import hashlib
import os
import re
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "LeitorQR" / "Resources" / "ThreatFeed"

PREFIX_BYTES = 6

# 每条：名称、URL、类型（hosts / domains / urls / mixed）
FEEDS = [
    (
        "Phishing Army",
        "https://phishing.army/download/phishing_army_blocklist_extended.txt",
        "mixed",
    ),
    (
        "malware-filter",
        "https://malware-filter.gitlab.io/malware-filter/phishing-filter.txt",
        "mixed",
    ),
    (
        "CERT Polska",
        "https://hole.cert.pl/domains/v2/domains.txt",
        "domains",
    ),
    (
        "OpenPhish",
        "https://raw.githubusercontent.com/openphish/public_feed/refs/heads/main/feed.txt",
        "urls",
    ),
]

# 名单里明确标注为「无害的过滤测试域名」，不能当成风险。
ALLOWLIST = {"amiprotected.it", "www.amiprotected.it"}

HOST_RE = re.compile(r"^[a-z0-9](?:[a-z0-9\-_]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9\-_]*[a-z0-9])?)+$")
HOSTS_LINE_RE = re.compile(r"^(?:0\.0\.0\.0|127\.0\.0\.1)\s+(\S+)")


def download(url: str) -> str:
    request = urllib.request.Request(url, headers={"User-Agent": "LeitorQR-FeedBuilder/1"})
    with urllib.request.urlopen(request, timeout=90) as response:
        return response.read().decode("utf-8", errors="replace")


def normalize_host(value: str) -> str | None:
    host = value.strip().lower().rstrip(".")
    if not host or len(host) > 253 or " " in host:
        return None
    if host in ALLOWLIST:
        return None
    # 去掉可能的 scheme / 路径残留
    host = host.split("/")[0]
    if ":" in host and not host.count(":") > 1:
        host = host.split(":")[0]
    if not HOST_RE.match(host):
        return None
    # 公共后缀本身不收录：会把整个 TLD 拉黑。
    labels = host.split(".")
    if len(labels) < 2:
        return None
    return host


def normalize_url(value: str) -> str | None:
    url = value.strip()
    if not url.lower().startswith(("http://", "https://")):
        return None
    # 只保留到查询串，丢掉 fragment；协议统一成 https 以便同时命中 http/https。
    url = url.split("#", 1)[0]
    url = re.sub(r"^http://", "https://", url, flags=re.IGNORECASE)
    return url.lower()


def prefix_of(value: str) -> bytes:
    return hashlib.sha256(value.encode("utf-8")).digest()[:PREFIX_BYTES]


def parse_feed(text: str, kind: str, hosts: set[str], urls: set[str]) -> None:
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith(("#", "!", ";", "//")):
            continue
        if line.startswith("["):
            continue

        hosts_match = HOSTS_LINE_RE.match(line)
        if hosts_match:
            host = normalize_host(hosts_match.group(1))
            if host:
                hosts.add(host)
            continue

        if kind in ("mixed", "urls") and line.lower().startswith(("http://", "https://")):
            url = normalize_url(line)
            if url:
                urls.add(url)
                # 链接的域名也要收：名单常只给一条具体路径。
                host = normalize_host(url.split("://", 1)[1].split("/")[0])
                if host:
                    hosts.add(host)
            continue

        host = normalize_host(line)
        if host:
            hosts.add(host)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    args = parser.parse_args()

    hosts: set[str] = set()
    urls: set[str] = set()
    used_feeds: list[dict] = []

    with tempfile.TemporaryDirectory() as tmp:
        for name, url, kind in FEEDS:
            try:
                text = download(url)
            except Exception as error:  # noqa: BLE001 - 单个源失败不该拖垮整份名单
                print(f"skip {name}: {error}", file=sys.stderr)
                continue
            before_hosts, before_urls = len(hosts), len(urls)
            parse_feed(text, kind, hosts, urls)
            used_feeds.append(
                {
                    "name": name,
                    "url": url,
                    "domains": len(hosts) - before_hosts,
                    "urls": len(urls) - before_urls,
                }
            )
            print(f"{name}: {len(hosts) - before_hosts} domains, {len(urls) - before_urls} urls")

    if len(hosts) < 1000:
        print("refusing to write: too few entries", file=sys.stderr)
        return 1

    domain_prefixes = sorted({prefix_of(h) for h in hosts})
    url_prefixes = sorted({prefix_of(u) for u in urls})

    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "domains.bin").write_bytes(b"".join(domain_prefixes))
    (args.out / "urls.bin").write_bytes(b"".join(url_prefixes))

    meta = {
        "version": 1,
        "prefixBytes": PREFIX_BYTES,
        "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "domainEntries": len(domain_prefixes),
        "urlEntries": len(url_prefixes),
        "feeds": used_feeds,
    }
    import json

    (args.out / "meta.json").write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    total = sum(
        os.path.getsize(args.out / name) for name in ("domains.bin", "urls.bin", "meta.json")
    )
    print(f"wrote {args.out} ({total / 1024 / 1024:.2f} MB) "
          f"domains={len(domain_prefixes)} urls={len(url_prefixes)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
