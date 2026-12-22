{# Some Mastercard trace IDs end in a filler (999999999, 000000000, MRL777777)
   that unrelated transactions share. An ID whose last six characters are one
   repeated digit identifies nothing, so it is returned as null. #}
{% macro usable_traceid(column_sql) -%}
case
    when right({{ column_sql }}, 6) in (
        '000000', '111111', '222222', '333333', '444444',
        '555555', '666666', '777777', '888888', '999999'
    ) then null
    else {{ column_sql }}
end
{%- endmacro %}
