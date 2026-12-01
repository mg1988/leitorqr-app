#!/usr/bin/env python3
"""为「内置安全域名库」和收尾修复补齐 Localizable.xcstrings 文案。

只新增/覆盖本脚本列出的 key，不动其他条目。
"""
import collections
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
XCSTRINGS = ROOT / "LeitorQR" / "Resources" / "Localizable.xcstrings"

LANGUAGES = (
    "pt-BR", "en", "en-GB", "es", "es-419", "fr", "fr-CA", "de", "it", "pt-PT",
    "nl", "pl", "sv", "da", "nb", "fi", "ru", "uk", "tr", "ar", "he", "hi",
    "id", "ms", "vi", "th", "ko", "ja", "zh-Hans", "zh-Hant",
)


def t(pt, en, zh_hans, zh_hant, es, fr, de, it, ja, ko, base=None):
    """同一套值铺满 30 种语言：没有专门译文的语种回落到英语。"""
    values = {
        "pt-BR": pt, "pt-PT": pt, "en": en, "en-GB": en,
        "zh-Hans": zh_hans, "zh-Hant": zh_hant,
        "es": es, "es-419": es, "fr": fr, "fr-CA": fr,
        "de": de, "it": it, "ja": ja, "ko": ko,
    }
    if base:
        values.update(base)
    return values


NEW_ENTRIES = {
    "history.export.freeLimitNote": {
        "comment": "Aviso: exportação limitada ao plano gratuito",
        "translations": t(
            pt="Exporta apenas %d dos %d registos. As versões anteriores ficam guardadas neste dispositivo.",
            en="Exports only %d of %d entries. Older ones stay on this device.",
            zh_hans="仅导出 %d / %d 条；更早的记录仍保留在本机。",
            zh_hant="僅匯出 %d / %d 筆；較早的紀錄仍保留在本機。",
            es="Exporta solo %d de %d registros. Los anteriores siguen en este dispositivo.",
            fr="Exporte seulement %d sur %d entrées. Les plus anciennes restent sur cet appareil.",
            de="Exportiert nur %d von %d Einträgen. Ältere bleiben auf diesem Gerät.",
            it="Esporta solo %d di %d voci. Le precedenti restano su questo dispositivo.",
            ja="%d / %d 件のみ書き出します。古い記録はこの端末に残ります。",
            ko="%d/%d개만 내보냅니다. 이전 기록은 이 기기에 남아 있습니다.",
        ),
    },
    "result.risk.knownSafe": {
        "comment": "Domínio conhecido e verificado",
        "translations": t(
            pt="Domínio conhecido",
            en="Known domain",
            zh_hans="已知的可信域名",
            zh_hant="已知的可信網域",
            es="Dominio conocido",
            fr="Domaine connu",
            de="Bekannte Domain",
            it="Dominio noto",
            ja="既知のドメイン",
            ko="알려진 도메인",
        ),
    },
    "result.risk.knownSafeDetail": {
        "comment": "Explicação para domínio da lista interna",
        "translations": t(
            pt="Este domínio está na lista de sites verificados incluída na app. Verificamos offline; nenhum link é enviado para fora.",
            en="This domain is on the verified-site list built into the app. Checks run offline; no link is sent anywhere.",
            zh_hans="该域名在 App 内置的已验证站点清单中。核对全程离线，不会上传任何链接。",
            zh_hant="該網域在 App 內建的已驗證網站清單中。核對全程離線，不會上傳任何連結。",
            es="Este dominio está en la lista de sitios verificados incluida en la app. La comprobación es sin conexión; no se envía ningún enlace.",
            fr="Ce domaine figure dans la liste de sites vérifiés intégrée à l’app. La vérification est hors ligne ; aucun lien n’est envoyé.",
            de="Diese Domain steht auf der in der App enthaltenen Liste geprüfter Seiten. Die Prüfung läuft offline; keine Links werden gesendet.",
            it="Questo dominio è nell’elenco di siti verificati incluso nell’app. Il controllo avviene offline; nessun link viene inviato.",
            ja="このドメインはアプリ内蔵の確認済みサイト一覧に含まれています。確認はオフラインで行われ、リンクは送信されません。",
            ko="이 도메인은 앱에 내장된 검증된 사이트 목록에 있습니다. 검사는 오프라인으로 진행되며 링크는 전송되지 않습니다.",
        ),
    },
    "security.knownSafe.title": {
        "comment": "Título do catálogo de domínios seguros",
        "translations": t(
            pt="Sites verificados",
            en="Verified Sites",
            zh_hans="已验证站点",
            zh_hant="已驗證網站",
            es="Sitios verificados",
            fr="Sites vérifiés",
            de="Geprüfte Seiten",
            it="Siti verificati",
            ja="確認済みサイト",
            ko="검증된 사이트",
        ),
    },
    "security.knownSafe.subtitle": {
        "comment": "Subtítulo do catálogo",
        "translations": t(
            pt="Consulte e pesquise a lista incluída",
            en="Browse and search the built-in list",
            zh_hans="查看并搜索内置清单",
            zh_hant="查看並搜尋內建清單",
            es="Consulte y busque la lista incluida",
            fr="Parcourez et recherchez la liste intégrée",
            de="Die integrierte Liste ansehen und durchsuchen",
            it="Sfoglia e cerca l’elenco integrato",
            ja="内蔵リストの閲覧・検索",
            ko="내장 목록 보기 및 검색",
        ),
    },
    "security.knownSafe.note": {
        "comment": "Nota do catálogo: lista local",
        "translations": t(
            pt="A lista é atualizada com cada versão da app e funciona 100%% offline.",
            en="The list ships with each app version and works 100%% offline.",
            zh_hans="清单随 App 版本更新，可 100%% 离线使用。",
            zh_hant="清單隨 App 版本更新，可 100%% 離線使用。",
            es="La lista se actualiza con cada versión de la app y funciona 100%% sin conexión.",
            fr="La liste est mise à jour à chaque version et fonctionne 100 %% hors ligne.",
            de="Die Liste wird mit jeder App-Version aktualisiert und funktioniert zu 100 %% offline.",
            it="L’elenco viene aggiornato con ogni versione e funziona al 100 %% offline.",
            ja="リストはアプリのバージョンごとに更新され、100%% オフラインで動作します。",
            ko="목록은 앱 버전마다 업데이트되며 100%% 오프라인으로 작동합니다.",
        ),
    },
    "security.knownSafe.search": {
        "comment": "Placeholder de busca no catálogo",
        "translations": t(
            pt="Pesquisar domínio",
            en="Search domain",
            zh_hans="搜索域名",
            zh_hant="搜尋網域",
            es="Buscar dominio",
            fr="Rechercher un domaine",
            de="Domain suchen",
            it="Cerca dominio",
            ja="ドメインを検索",
            ko="도메인 검색",
        ),
    },
    "security.knownSafe.count": {
        "comment": "%d domínios na lista",
        "translations": t(
            pt="%d domínios na lista",
            en="%d domains in the list",
            zh_hans="清单中共 %d 个域名",
            zh_hant="清單中共 %d 個網域",
            es="%d dominios en la lista",
            fr="%d domaines dans la liste",
            de="%d Domains in der Liste",
            it="%d domini nell’elenco",
            ja="リスト内のドメイン %d 件",
            ko="목록에 도메인 %d개",
        ),
    },
    "security.knownSafe.empty": {
        "comment": "Sem resultados na busca",
        "translations": t(
            pt="Nenhum domínio encontrado",
            en="No matching domain",
            zh_hans="没有匹配的域名",
            zh_hant="沒有符合的網域",
            es="No se encontró ningún dominio",
            fr="Aucun domaine trouvé",
            de="Keine Domain gefunden",
            it="Nessun dominio trovato",
            ja="一致するドメインがありません",
            ko="일치하는 도메인이 없습니다",
        ),
    },
}


def main():
    data = json.load(open(XCSTRINGS), object_pairs_hook=collections.OrderedDict)
    strings = data["strings"]

    for key, info in NEW_ENTRIES.items():
        entry = strings.setdefault(key, collections.OrderedDict())
        entry["comment"] = info["comment"]
        entry["extractionState"] = "manual"
        locs = entry.setdefault("localizations", collections.OrderedDict())
        for lang in LANGUAGES:
            value = info["translations"].get(lang, info["translations"]["en"])
            locs[lang] = collections.OrderedDict([
                ("stringUnit", collections.OrderedDict([
                    ("state", "translated"),
                    ("value", value),
                ]))
            ])

    with open(XCSTRINGS, "w", encoding="utf-8") as handle:
        json.dump(data, handle, ensure_ascii=False, indent=2)
        handle.write("\n")

    print(f"Added {len(NEW_ENTRIES)} entries to Localizable.xcstrings.")


if __name__ == "__main__":
    main()
