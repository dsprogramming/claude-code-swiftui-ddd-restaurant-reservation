#!/bin/bash
#
# Вартовий меж шарів.
#
# Поки проєкт живе в одному таргеті (ADR-12), компілятор не забороняє звернення
# через шар — цей скрипт є єдиним автоматичним захистом меж, тому він обов'язковий,
# а не опційний, і падає збіркою.
#
# Правила дослівно повторюють таблицю залежностей з docs/03-Architecture.md, розділ 2.
# Після міграції на SPM (крок 21) більшість перевірок стануть надлишковими —
# їх зніме компілятор, і скрипт скоротиться.
#
# Використання:
#   Scripts/check-layers.sh              перевірити проєкт
#   Scripts/check-layers.sh --self-test  перевірити, що сам вартовий працює

set -uo pipefail

ROOT="${SRCROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
SRC="$ROOT/RestaurantReservation"
STATUS=0

DOMAIN="$SRC/Domain"
APPLICATION="$SRC/Application"
INFRASTRUCTURE="$SRC/Infrastructure"
DESIGN_SYSTEM="$SRC/DesignSystem"
FEATURES="$SRC/Features"
CATALOG="$FEATURES/RestaurantCatalog"
RESERVATIONS="$FEATURES/Reservations"

# Формат повідомлення — «файл:рядок: error: текст», щоб Xcode показав його інлайново.
report() {
	echo "$1: error: $2"
	STATUS=1
}

# scan <тека> <ERE> <повідомлення> [тека-виняток]
scan() {
	local dir="$1" pattern="$2" message="$3" exclude="${4:-}"
	[ -d "$dir" ] || return 0
	local hits
	hits=$(grep -rnE --include='*.swift' -- "$pattern" "$dir" 2>/dev/null) || return 0
	while IFS= read -r hit; do
		[ -n "$hit" ] || continue
		local file="${hit%%:*}"
		local rest="${hit#*:}"
		local line="${rest%%:*}"
		local code="${rest#*:}"
		[ -n "$exclude" ] && [[ "$file" == "$exclude"/* ]] && continue
		# Згадка в коментарі порушенням не є: докстрінг має право пояснювати,
		# чому саме цей тип тут не використовується.
		[[ "$code" =~ ^[[:space:]]*(//|\*|/\*) ]] && continue
		report "$file:$line" "$message"
	done <<< "$hits"
}

# Імена типів, оголошених у теці, — основа перевірок «шар X не згадує типи шару Y».
types_in() {
	local dir="$1"
	[ -d "$dir" ] || return 0
	grep -rhoE --include='*.swift' \
		'\b(struct|enum|class|actor|protocol|typealias) [A-Z][A-Za-z0-9_]*' "$dir" 2>/dev/null \
		| awk '{ print $NF }' | sort -u
}

# forbid_types <тека> <список типів> <повідомлення>
#
# Перевірка текстова, тому свідомо консервативна: краще пропустити порушення,
# ніж зупинити роботу хибним спрацюванням. Компілятор усе одно перевірить це
# на кроці 21 — вартовий лише скорочує час до виявлення.
#
# Імена, які перевірювана тека оголошує сама, не рахуються згадкою чужого типу:
# вкладений `RestaurantListViewState.Row` — власний тип фічі, а не той `Row`,
# що лежить в Infrastructure. Двох top-level типів з одним іменем в одному
# таргеті бути не може, тож справжнє порушення цей фільтр не ховає.
forbid_types() {
	local dir="$1" types="$2" message="$3"
	[ -d "$dir" ] || return 0
	[ -n "$types" ] || return 0
	local own
	own=$(types_in "$dir")
	while IFS= read -r type; do
		[ -n "$type" ] || continue
		grep -qxF -- "$type" <<< "$own" && continue
		scan "$dir" "\\b${type}\\b" "$message: $type"
	done <<< "$types"
}

# --- Інфраструктура локалізації -----------------------------------------------
#
# Порожній каталог не потрапляє в бандл, тому перевірити його наявність тестом
# неможливо — інваріант репозиторію перевіряється тут.

if [ ! -f "$SRC/Localizable.xcstrings" ]; then
	report "$SRC/Localizable.xcstrings:1" \
		"String Catalog відсутній: усі показувані рядки живуть у ньому, не в коді"
fi

# --- Domain: тільки Foundation ------------------------------------------------

if [ -d "$DOMAIN" ]; then
	imports=$(grep -rnE --include='*.swift' '^import ' "$DOMAIN" 2>/dev/null \
		| grep -vE ':import Foundation$') || true
	while IFS= read -r hit; do
		[ -n "$hit" ] || continue
		file="${hit%%:*}"
		rest="${hit#*:}"
		line="${rest%%:*}"
		report "$file:$line" "Domain імпортує лише Foundation (Архітектура, розділ 2)"
	done <<< "$imports"
fi

scan "$DOMAIN" '\bDate\(\)' "Domain не читає системний час: now передається параметром (ADR-07)"
scan "$DOMAIN" '\bUUID\(\)' "Domain не генерує ідентифікатори: id передається параметром"
scan "$DOMAIN" '\b(URLSession|UserDefaults|FileManager|NotificationCenter)\b' \
	"Domain не має побічних ефектів"

# async у домені припустимий лише в протоколах репозиторіїв (крок 8).
scan "$DOMAIN" '\basync\b' \
	"Domain синхронний; async дозволений лише в Domain/Repositories" \
	"$DOMAIN/Repositories"

# --- Application --------------------------------------------------------------

scan "$APPLICATION" '^import SwiftUI' "Application не знає про UI"
forbid_types "$APPLICATION" "$(types_in "$INFRASTRUCTURE")" \
	"Application не залежить від Infrastructure — залежність інвертована протоколом"
forbid_types "$APPLICATION" "$(types_in "$FEATURES")" "Application не знає про фічі"

# --- Infrastructure -----------------------------------------------------------

scan "$INFRASTRUCTURE" '^import SwiftUI' "Infrastructure не знає про UI"
forbid_types "$INFRASTRUCTURE" "$(types_in "$APPLICATION")" \
	"Infrastructure реалізує протоколи Domain, а не залежить від Application"

# --- DesignSystem -------------------------------------------------------------

forbid_types "$DESIGN_SYSTEM" "$(types_in "$DOMAIN")" \
	"DesignSystem не знає доменних типів: компонент приймає tone, а не ReservationStatus"
forbid_types "$DESIGN_SYSTEM" "$(types_in "$APPLICATION")" "DesignSystem не знає про Application"

# --- Features -----------------------------------------------------------------

forbid_types "$FEATURES" "$(types_in "$INFRASTRUCTURE")" \
	"Фіча не інстанціює інфраструктуру — це робота Composition Root"
forbid_types "$CATALOG" "$(types_in "$RESERVATIONS")" \
	"Фічі не бачать одна одну: перехід між ними — замикання із залежностей"
forbid_types "$RESERVATIONS" "$(types_in "$CATALOG")" \
	"Фічі не бачать одна одну: перехід між ними — замикання із залежностей"

# --- Самоперевірка ------------------------------------------------------------
#
# На порожньому проєкті вартовий не має що ловити, тож «скрипт пройшов» ще нічого
# не доводить. Самоперевірка підкладає завідомі порушення й вимагає, щоб вони впали.

if [ "${1:-}" = "--self-test" ]; then
	probe_domain="$DOMAIN/ValueObjects/__LayerGuardProbe.swift"
	probe_feature="$CATALOG/List/__LayerGuardProbe.swift"
	trap 'rm -f "$probe_domain" "$probe_feature"' EXIT

	mkdir -p "$(dirname "$probe_domain")" "$(dirname "$probe_feature")"
	printf 'import SwiftUI\n\nstruct Probe {\n\tlet at = Date()\n}\n' > "$probe_domain"
	printf 'struct FeatureProbe {\n\tlet repo = InMemoryReservationRepositoryProbe()\n}\n' > "$probe_feature"
	# Тип, який фіча не має права згадувати, оголошується в Infrastructure.
	probe_infra="$INFRASTRUCTURE/InMemory/__LayerGuardProbe.swift"
	printf 'struct InMemoryReservationRepositoryProbe {}\n' > "$probe_infra"
	trap 'rm -f "$probe_domain" "$probe_feature" "$probe_infra"' EXIT

	if "$0" > /dev/null 2>&1; then
		echo "САМОПЕРЕВІРКА ПРОВАЛЕНА: вартовий не побачив підкладених порушень"
		exit 1
	fi
	echo "Самоперевірка пройдена: порушення в Domain і Features виявлені."
	exit 0
fi

if [ "$STATUS" -ne 0 ]; then
	echo "note: межі шарів — docs/03-Architecture.md, розділ 2"
fi

exit "$STATUS"
