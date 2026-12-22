{# Gives every piece of card evidence one group label, in the temp table
   card_lifecycle_label (node, label). Evidence joined by any chain of links
   gets the same label: each round takes the lowest label among its neighbours,
   and the rounds stop when no label changes. Run as a pre-hook, so the temp
   table lives in the same session as the model that reads it. #}
{% macro label_card_lifecycle_groups(links, max_rounds=30) %}
{% if execute %}
    {% do run_query("drop table if exists card_lifecycle_edge") %}
    {% do run_query("drop table if exists card_lifecycle_label") %}
    {% do run_query("drop table if exists card_lifecycle_label_next") %}

    {% do run_query(
        "create temp table card_lifecycle_edge distkey(node) as "
        ~ "select left_node as node, right_node as neighbour from " ~ links
        ~ " union select right_node, left_node from " ~ links
    ) %}
    {% do run_query(
        "create temp table card_lifecycle_label distkey(node) as "
        ~ "select distinct node, node as label from card_lifecycle_edge"
    ) %}

    {% set state = namespace(done=false) %}
    {% for round in range(max_rounds) if not state.done %}
        {% do run_query(
            "create temp table card_lifecycle_label_next distkey(node) as "
            ~ "select l.node, least(l.label, n.label) as label "
            ~ "from card_lifecycle_label l "
            ~ "inner join (select e.node, min(p.label) as label "
            ~ "from card_lifecycle_edge e "
            ~ "inner join card_lifecycle_label p on p.node = e.neighbour "
            ~ "group by e.node) n on n.node = l.node"
        ) %}
        {% set changed = run_query(
            "select count(*) from card_lifecycle_label_next a "
            ~ "inner join card_lifecycle_label b on b.node = a.node "
            ~ "where a.label <> b.label"
        ).columns[0].values()[0] | int %}
        {% do run_query("drop table card_lifecycle_label") %}
        {% do run_query("alter table card_lifecycle_label_next rename to card_lifecycle_label") %}
        {% do log("card lifecycle groups: round " ~ loop.index ~ ", " ~ changed ~ " labels changed", info=true) %}
        {% if changed == 0 %}{% set state.done = true %}{% endif %}
    {% endfor %}

    {% if not state.done %}
        {% do exceptions.raise_compiler_error(
            "Card lifecycle groups did not settle in " ~ max_rounds ~ " rounds."
        ) %}
    {% endif %}
{% endif %}
{% endmacro %}
