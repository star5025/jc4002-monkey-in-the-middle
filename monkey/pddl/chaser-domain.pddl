; Chaser (monkey) domain: it only cares about its own route
(define (domain chaser)
  (:requirements :strips :typing)
  (:types cell agent)
  (:predicates
    (at ?a - agent ?c - cell)
    (can-move ?from - cell ?to - cell))
  (:action move
    :parameters (?a - agent ?f - cell ?t - cell)
    :precondition (and (at ?a ?f) (can-move ?f ?t))
    :effect (and (at ?a ?t) (not (at ?a ?f))))
)
