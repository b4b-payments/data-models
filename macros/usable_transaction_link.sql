{# The portals write 0 or 100000000000000 when a record has no transaction link.
   Unrelated cards share those values, so they are returned as null. #}
{% macro usable_transaction_link(column_sql) -%}
case
    when {{ column_sql }} in ('0', '100000000000000') then null
    else {{ column_sql }}
end
{%- endmacro %}
