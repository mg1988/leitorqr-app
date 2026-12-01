#!/usr/bin/env python3
"""补齐「风险名单」相关的界面文案（30 种语言）。

只新增/覆盖本脚本列出的 key。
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


def t(pt, en, zh_hans, zh_hant, es, fr, de, it, ja, ko):
    values = {
        "pt-BR": pt, "pt-PT": pt, "en": en, "en-GB": en,
        "zh-Hans": zh_hans, "zh-Hant": zh_hant,
        "es": es, "es-419": es, "fr": fr, "fr-CA": fr,
        "de": de, "it": it, "ja": ja, "ko": ko,
    }
    return values


NEW_ENTRIES = {
    "risk.finding.listedDomain": {
        "comment": "Domínio presente numa lista de phishing",
        "translations": t(
            pt="Este domínio está numa lista pública de sites de phishing",
            en="This domain is on a public phishing list",
            zh_hans="该域名在公开的钓鱼网站名单中",
            zh_hant="該網域在公開的釣魚網站名單中",
            es="Este dominio está en una lista pública de sitios de phishing",
            fr="Ce domaine figure sur une liste publique de sites d’hameçonnage",
            de="Diese Domain steht auf einer öffentlichen Phishing-Liste",
            it="Questo dominio è in un elenco pubblico di siti di phishing",
            ja="このドメインは公開のフィッシングサイト一覧に含まれています",
            ko="이 도메인은 공개 피싱 사이트 목록에 있습니다",
        ),
    },
    "risk.finding.listedURL": {
        "comment": "URL presente numa lista de phishing",
        "translations": t(
            pt="Esta ligação exata está numa lista pública de sites de phishing",
            en="This exact link is on a public phishing list",
            zh_hans="该链接本身在公开的钓鱼网站名单中",
            zh_hant="該連結本身在公開的釣魚網站名單中",
            es="Este enlace exacto está en una lista pública de sitios de phishing",
            fr="Ce lien exact figure sur une liste publique de sites d’hameçonnage",
            de="Genau dieser Link steht auf einer öffentlichen Phishing-Liste",
            it="Questo esatto link è in un elenco pubblico di siti di phishing",
            ja="このリンクそのものが公開のフィッシングサイト一覧に含まれています",
            ko="이 링크 자체가 공개 피싱 사이트 목록에 있습니다",
        ),
    },
    "security.threatFeed.title": {
        "comment": "Título da secção de lista de risco",
        "translations": t(
            pt="Lista de sites de risco",
            en="Risky Sites List",
            zh_hans="风险名单",
            zh_hant="風險名單",
            es="Lista de sitios de riesgo",
            fr="Liste des sites à risque",
            de="Liste riskanter Seiten",
            it="Elenco di siti a rischio",
            ja="リスクサイト一覧",
            ko="위험 사이트 목록",
        ),
    },
    "security.threatFeed.subtitle": {
        "comment": "Subtítulo do catálogo de riscos",
        "translations": t(
            pt="Sites sinalizados por fontes públicas",
            en="Sites flagged by public sources",
            zh_hans="公开来源标记的风险站点",
            zh_hant="公開來源標記的風險網站",
            es="Sitios señalados por fuentes públicas",
            fr="Sites signalés par des sources publiques",
            de="Von öffentlichen Quellen gemeldete Seiten",
            it="Siti segnalati da fonti pubbliche",
            ja="公開情報で報告されたサイト",
            ko="공개 출처가 신고한 사이트",
        ),
    },
    "security.threatFeed.count": {
        "comment": "%d entradas na lista",
        "translations": t(
            pt="%d entradas na lista",
            en="%d entries in the list",
            zh_hans="名单共 %d 条",
            zh_hant="名單共 %d 條",
            es="%d entradas en la lista",
            fr="%d entrées dans la liste",
            de="%d Einträge in der Liste",
            it="%d voci nell’elenco",
            ja="一覧のエントリ数 %d",
            ko="목록 항목 %d개",
        ),
    },
    "security.threatFeed.updated": {
        "comment": "Última atualização da lista",
        "translations": t(
            pt="Atualizada em %@",
            en="Updated on %@",
            zh_hans="更新时间 %@",
            zh_hant="更新時間 %@",
            es="Actualizada el %@",
            fr="Mise à jour le %@",
            de="Aktualisiert am %@",
            it="Aggiornata il %@",
            ja="更新日 %@",
            ko="업데이트 %@",
        ),
    },
    "security.threatFeed.neverUpdated": {
        "comment": "Lista incluída na app, nunca atualizada",
        "translations": t(
            pt="Lista incluída na app. Ainda não foi atualizada.",
            en="List built into the app. Not updated yet.",
            zh_hans="正在使用 App 内置名单，尚未更新过。",
            zh_hant="正在使用 App 內建名單，尚未更新過。",
            es="Lista incluida en la app. Aún no se ha actualizado.",
            fr="Liste intégrée à l’app. Pas encore mise à jour.",
            de="In die App integrierte Liste. Noch nicht aktualisiert.",
            it="Elenco incluso nell’app. Non ancora aggiornato.",
            ja="アプリ内蔵の一覧です。まだ更新されていません。",
            ko="앱에 포함된 목록입니다. 아직 업데이트되지 않았습니다.",
        ),
    },
    "security.threatFeed.autoUpdate": {
        "comment": "Toggle de atualização automática da lista",
        "translations": t(
            pt="Atualizar a lista automaticamente",
            en="Update the list automatically",
            zh_hans="自动更新名单",
            zh_hant="自動更新名單",
            es="Actualizar la lista automáticamente",
            fr="Mettre à jour la liste automatiquement",
            de="Liste automatisch aktualisieren",
            it="Aggiorna l’elenco automaticamente",
            ja="一覧を自動で更新",
            ko="목록 자동 업데이트",
        ),
    },
    "security.threatFeed.autoUpdateDesc": {
        "comment": "Explicação do toggle",
        "translations": t(
            pt="A app transfere apenas a lista de hashes. Os links que lê nunca são enviados.",
            en="The app downloads only the hash list. Links you scan are never sent.",
            zh_hans="仅下载哈希名单，扫到的链接绝不会被上传。",
            zh_hant="僅下載雜湊名單，掃到的連結絕不會被上傳。",
            es="La app descarga solo la lista de hashes. Los enlaces que escaneas nunca se envían.",
            fr="L’app télécharge uniquement la liste de hachages. Les liens scannés ne sont jamais envoyés.",
            de="Die App lädt nur die Hash-Liste. Gescannte Links werden nie gesendet.",
            it="L’app scarica solo l’elenco di hash. I link scansionati non vengono mai inviati.",
            ja="ダウンロードするのはハッシュ一覧のみ。スキャンしたリンクは送信されません。",
            ko="해시 목록만 내려받습니다. 스캔한 링크는 절대 전송되지 않습니다.",
        ),
    },
    "security.threatFeed.updateNow": {
        "comment": "Botão de atualização manual",
        "translations": t(
            pt="Atualizar agora",
            en="Update now",
            zh_hans="立即更新",
            zh_hant="立即更新",
            es="Actualizar ahora",
            fr="Mettre à jour",
            de="Jetzt aktualisieren",
            it="Aggiorna ora",
            ja="今すぐ更新",
            ko="지금 업데이트",
        ),
    },
    "security.threatFeed.updating": {
        "comment": "Estado: a atualizar",
        "translations": t(
            pt="A atualizar…",
            en="Updating…",
            zh_hans="正在更新…",
            zh_hant="正在更新…",
            es="Actualizando…",
            fr="Mise à jour…",
            de="Wird aktualisiert…",
            it="Aggiornamento…",
            ja="更新中…",
            ko="업데이트 중…",
        ),
    },
    "security.threatFeed.footer": {
        "comment": "Rodapé: privacidade da lista",
        "translations": t(
            pt="As entradas são guardadas apenas como hashes no seu dispositivo. A verificação é feita localmente.",
            en="Entries are stored only as hashes on your device. Checks run locally.",
            zh_hans="名单只以哈希形式保存在本机，核对完全在本地完成。",
            zh_hant="名單只以雜湊形式保存在本機，核對完全在本機完成。",
            es="Las entradas se guardan solo como hashes en tu dispositivo. La comprobación es local.",
            fr="Les entrées sont stockées uniquement sous forme de hachages sur votre appareil. La vérification est locale.",
            de="Einträge werden nur als Hashes auf Ihrem Gerät gespeichert. Die Prüfung erfolgt lokal.",
            it="Le voci sono salvate solo come hash sul dispositivo. Il controllo avviene in locale.",
            ja="エントリはハッシュとしてのみ端末に保存され、照合は端末内で行われます。",
            ko="항목은 기기에 해시 형태로만 저장되며 검사는 기기에서 수행됩니다.",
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
    print(f"Added {len(NEW_ENTRIES)} entries.")


if __name__ == "__main__":
    main()
