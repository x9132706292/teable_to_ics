#!/bin/bash

# ================= НАСТРОЙКИ =================
API_URL="https://teable.host/api/table/tblxxxxxxxxxxxxxxxx/record?fieldKeyType=name&cellFormat=json"
API_TOKEN="_YOUR_API_TOKEN_"
OUTPUT_FILE="calendar.ics"
CALENDAR_NAME="Дни рождения"
CALENDAR_DESC="Автоматически сгенерированный календарь дней рождения"
# =============================================

# Проверка наличия jq
if ! command -v jq &> /dev/null; then
    echo "❌ Ошибка: требуется утилита 'jq' для парсинга JSON"
    echo "Установите: sudo apt install jq  (Debian/Ubuntu) или brew install jq (macOS)"
    exit 1
fi

# Функция экранирования текста для iCalendar
escape_ics() {
    local text="$1"
    # Экранирование: запятые, точки с запятой, обратные слэши, переносы строк
    text="${text//\\/\\\\}"
    text="${text//,/\\,}"
    text="${text//;/\\;}"
    text="${text//$'\n'/\\n}"
    # Ограничение длины строки (fold) по стандарту iCalendar
    echo "$text" | fold -w 75 -s | sed '1!s/^/ /'
}

# Функция преобразования даты в формат iCalendar (YYYYMMDD)
to_ics_date() {
    local date_str="$1"
    # Обрезаем до даты и убираем разделители
    echo "${date_str:0:10}" | tr -d '-'
}

# Получаем данные от API
echo "📡 Загрузка данных с API..."
response=$(curl -s -X GET "$API_URL" \
    -H "Authorization: Bearer $API_TOKEN" \
    -H "Accept: application/json")

# Проверка на ошибки
if [[ -z "$response" ]] || ! echo "$response" | jq -e '.records' &> /dev/null; then
    echo "❌ Ошибка: не удалось получить или распарсить JSON"
    exit 1
fi

# Создаём заголовок .ics файла
cat > "$OUTPUT_FILE" << EOF
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Birthday Calendar Script//RU
CALSCALE:GREGORIAN
METHOD:PUBLISH
X-WR-CALNAME:$(escape_ics "$CALENDAR_NAME")
X-WR-CALDESC:$(escape_ics "$CALENDAR_DESC")
BEGIN:VTIMEZONE
TZID:Europe/Moscow
BEGIN:STANDARD
DTSTART:19701025T030000
RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
TZOFFSETFROM:+0400
TZOFFSETTO:+0300
TZNAME:MSK
END:STANDARD
END:VTIMEZONE
EOF

# Обрабатываем каждую запись
echo "🔄 Обработка записей..."
record_count=0

echo "$response" | jq -c '.records[]' | while read -r record; do
    # Извлекаем поля
    event_name=$(echo "$record" | jq -r '.fields["Событие"] // empty')
    event_date=$(echo "$record" | jq -r '.fields["Дата"] // empty')
    birth_date=$(echo "$record" | jq -r '.fields["ДР"] // empty')
    age=$(echo "$record" | jq -r '.fields["Возраст"] // "0"')
    record_id=$(echo "$record" | jq -r '.id // empty')

    # Пропускаем неполные записи
    if [[ -z "$event_name" || -z "$event_date" || "$event_name" == "null" ]]; then
        continue
    fi

    # Форматируем даты
    ics_start=$(to_ics_date "$event_date")

    # Генерируем уникальный UID
    uid="${record_id}@birthdays.local"

    # Текущая метка времени для DTSTAMP
    dtstamp=$(date -u +"%Y%m%dT%H%M%SZ")

    # Подготавливаем описание
    description=""
    if [[ "$age" != "0" && "$age" != "null" ]]; then
        description="${description} • Возраст: ${age} лет"
    fi
    if [[ -n "$birth_date" && "$birth_date" != "null" ]]; then
        birth_year="${birth_date:0:4}"
        description="${description} • Год события: ${birth_year}"
    fi

    # Записываем событие в файл
    cat >> "$OUTPUT_FILE" << EOF
BEGIN:VEVENT
UID:$(escape_ics "$uid")
DTSTAMP:$dtstamp
DTSTART;VALUE=DATE:$ics_start
SUMMARY:$(escape_ics "$event_name")
DESCRIPTION:$(escape_ics "$description")
RRULE:FREQ=YEARLY
TRANSP:TRANSPARENT
END:VEVENT
EOF

    ((record_count++))
    echo "✓ Добавлено: $event_name ($event_date)"
done

# Закрываем календарь
echo "END:VCALENDAR" >> "$OUTPUT_FILE"

echo ""
echo "✅ Готово! Файл сохранён: $OUTPUT_FILE"
echo "📊 Всего событий: $(grep -c '^BEGIN:VEVENT' "$OUTPUT_FILE")"
