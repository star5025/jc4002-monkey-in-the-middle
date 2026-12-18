(define (domain monkey)
  (:requirements :strips :typing)
  (:types cell agent)

  (:predicates
    (at ?a - agent ?c - cell)
    (holds ?a - agent)
    (ball-at ?c - cell)
    (can-move ?from - cell ?to - cell)
    (can-pass ?from - cell ?to - cell))

  (:action move
    :parameters (?a - agent ?f - cell ?t - cell)
    :precondition (and (at ?a ?f) (can-move ?f ?t))
    :effect (and (at ?a ?t) (not (at ?a ?f))))

  (:action pass
    :parameters (?a - agent ?f - cell ?t - cell)
    :precondition (and (at ?a ?f) (holds ?a) (can-pass ?f ?t))
    :effect (and (ball-at ?t) (not (holds ?a))))
)
