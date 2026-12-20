/* =====================================================================
   Monkey in the Middle - JC4002 group assignment prototype
   ---------------------------------------------------------------------
   Rules (v1)
     - 7x7 board, no walls, three roles: one monkey + two humans
     - One action per player per turn: move one cell, pass, or use an item
     - A pass travels 2 cells (straight or diagonal); the midpoint must be empty
       of the monkey, otherwise the pass is intercepted
     - A pass may land on an empty cell; whoever steps onto the ball gets it
     - A monkey that gets the ball swaps roles with the thrower
     - Scoring: completed pass +1, interception +1 (monkey), pickup +1, golden +2
     - Target 8 points; hard limit 100 turns

   Running
     ?- [monkey].
     ?- start.          play interactively in the terminal
     ?- [web]. start_web.   play in a browser on http://127.0.0.1:8777/
     ?- demo([...]).    replay a scripted list of commands (testing)

   PDDL
     pddl/holder-domain.pddl   // holder: move + pass (the ball is an object)
     pddl/chaser-domain.pddl   // chaser: move only
     pddl/problem.pddl         // rewritten by Prolog before every planner call
     The planner only decides HOW to reach a goal; Prolog picks the goal.
   ===================================================================== */

:- use_module(library(lists)).
:- use_module(library(random)).
:- use_module(library(readutil)).
:- use_module('pyperplan_runner.pl').

% Base directory: the folder holding monkey.pl, so the game runs from anywhere
:- dynamic base_dir/1.
:- ( prolog_load_context(directory, D), assertz(base_dir(D)) ).
% PDDL path: use the pddl/ subfolder if present, otherwise the same folder (flat layout)
pddl_path(Name, Path) :-
    base_dir(D),
    atomic_list_concat([D, '/pddl'], Dir),
    (   exists_directory(Dir)
    ->  atomic_list_concat([Dir, '/', Name], Path)
    ;   atomic_list_concat([D, '/', Name], Path)
    ).


% ------------------------------------------------------------------ state
:- dynamic role/2, pos/2, ball/1, last_touch/1, last_pass/2, score/2, turn/1, stat/2,
           ground/2, inventory/2, plan/2, plan_goal/2, team_target/1,
           win_score/1, max_turn/1,
           pending/2, feint/1, magnet/2, end_winner/1, % AI item slot, feint flag, magnet steps left, memoised result
           warned_planner/0,             % print the planner-unavailable warning only once
           step_hook/1.                  % optional observer (web layer); no clauses by default

size(7).
max_turn(100).
win_score(8).

players([you, h1, h2]).

% ------------------------------------------------------------------ geometry
in_board(R-C) :- size(N), R >= 1, R =< N, C >= 1, C =< N.

% Enumerating cells: in_board/1 needs both arguments bound, so it is not a generator
board_cell(R-C) :- size(N), between(1,N,R), between(1,N,C).

dist(R1-C1, R2-C2, D) :- D is abs(R1-R2) + abs(C1-C2).        % Manhattan: steps for a 4-way mover
cdist(R1-C1, R2-C2, D) :- D is max(abs(R1-R2), abs(C1-C2)).    % Chebyshev: steps for an 8-way mover

cell_adj4(R-C, R2-C2) :- member(DR, [-1,0,1]), member(DC, [-1,0,1]),
    (DR =\= 0 ; DC =\= 0), abs(DR) + abs(DC) =:= 1,
    R2 is R+DR, C2 is C+DC, in_board(R2-C2).

cell_adj8(R-C, R2-C2) :- member(DR, [-1,0,1]), member(DC, [-1,0,1]),
    (DR =\= 0 ; DC =\= 0),
    R2 is R+DR, C2 is C+DC, in_board(R2-C2).

% Which moves a role may make (humans 4-way, monkey 8-way)
step_mode(4, From, To) :- cell_adj4(From, To).
step_mode(8, From, To) :- cell_adj8(From, To).

% Handoff: one cell, 8-way (orthogonal or diagonal), only to an adjacent human
% (no midpoint, cannot be intercepted)
% Pass: 0 or 2 cells on each axis, but not a zero move
pass_vec(DR, DC) :- member(DR, [-2,0,2]), member(DC, [-2,0,2]),
    (DR =\= 0 ; DC =\= 0).

pass_target(R-C, R2-C2) :- pass_vec(DR, DC), R2 is R+DR, C2 is C+DC, in_board(R2-C2).

handoff_target(R-C, R2-C2) :-
    member(DR, [-1,0,1]), member(DC, [-1,0,1]),
    max(abs(DR), abs(DC)) =:= 1,          % 8-way: a hand-off reaches the four diagonals too
    R2 is R+DR, C2 is C+DC, in_board(R2-C2),
    pos(Q, R2-C2), role(Q, human).

% Legal pass: a 2-cell throw (interceptable, may land on an empty cell) or a 1-cell handoff
% Legal pass for the player: the landing cell must not be the monkey's cell;
% a monkey on the midpoint is allowed - the thrower takes the risk, do_pass decides
legal_pass(From, To) :- handoff_target(From, To).
legal_pass(From, To) :- pass_target(From, To), \+ (pos(M, To), role(M, monkey)).

% "Safe pass" used by the AI and by the planner: excludes the midpoint and the
% landing cell. The two side cells of the interception zone are a lunge the
% thrower cannot always anticipate, so a "safe" throw can still be picked off -
% which is what makes plans obsolete in the middle of a game.
safe_pass(From, To) :-
    legal_pass(From, To),
    \+ air_blocked(From, To).

midpoint(R1-C1, R2-C2, Rm-Cm) :-
    Rm is (R1+R2)//2, Cm is (C1+C2)//2.

% ------------------------------------------------------------------ initialisation
init :-
    retractall(role(_,_)), retractall(pos(_,_)), retractall(ball(_)),
    retractall(last_touch(_)), retractall(score(_,_)), retractall(turn(_)),
    assertz(role(you, monkey)), assertz(role(h1, human)), assertz(role(h2, human)),
    % Starting triangle: no two of these cells are within passing range, so nobody
    % can score on turn 1 - the old layout (2-4 / 6-4 / 4-2) had two passable pairs.
    % Seats are still shuffled so that seat position cannot bias win rates.
    random_permutation([2-5, 4-2, 6-5], [S1,S2,S3]),
    assertz(pos(you, S1)), assertz(pos(h1, S2)), assertz(pos(h2, S3)),
    random_permutation([h1,h2], [H|_]),          % either human may start with the ball
    assertz(ball(held(H))), assertz(last_touch(H)),
    assertz(score(you,0)), assertz(score(h1,0)), assertz(score(h2,0)),
    assertz(turn(1)),
    retractall(ground(_,_)), retractall(inventory(_,_)), retractall(plan(_,_)),
    retractall(plan_goal(_,_)), retractall(last_pass(_,_)),
    retractall(stat(_,_)), retractall(feint(_)), retractall(magnet(_,_)), retractall(pending(_,_)),
    retractall(team_target(_)), retractall(end_winner(_)), retractall(warned_planner),
    forall(member(P, [you,h1,h2]), assertz(inventory(P, []))),
    % Write the default problem.pddl at start-up (the brief asks for the initial problem file)
    init_problem.

% Write the initial problem.pddl (the brief asks for the starting problem file).
% Uses holder_goal/3 so the goal is the one the holder would actually plan for.
init_problem :-
    catch(( problem_file(File), ball(held(H)), pos(H, HP),
            ( holder_goal(H, HP, G) -> true ; G = HP ),
            write_problem(File, HP, G) ), _, true).

% ------------------------------------------------------------------ display
marker_at(R, C, Ch) :-
    (   pos(you, R-C) -> Ch = '@'                       % the player is always @
    ;   pos(P, R-C), role(P, monkey) -> Ch = 'M'        % AI monkey
    ;   pos(_, R-C) -> Ch = 'h'                         % AI human
    ;   ball(free(R-C)) -> Ch = 'o'                     % loose ball
    ;   ground(R-C, _) -> Ch = 'g'                      % item on the floor
    ;   Ch = '.'
    ).

draw_row(R) :-
    size(N), findall(Ch, (between(1,N,C), marker_at(R,C,Ch)), Row),
    atomic_list_concat(Row, ' ', S), format('~w | ~w~n', [R, S]),
    format('  |'), forall(between(1,N,_), format('---')), nl.

show :-
    size(N), format('~n     '),
    forall(between(1,N,C), format('~w ', [C])), nl,
    format('   +'),
    forall(between(1,N,_), format('--')), nl,
    forall(between(1,N,R), draw_row(R)),
    nl,
    pos(you, YouPos), format('You are at ~w~n', [YouPos]),
    forall(member(P, [you,h1,h2]),
           ( P == you
           -> true
           ;  pos(P, PA), role(P, PR),
              ( ball(held(P)) -> B = 'holding' ; B = '' ),
              format('  ~w ~w at ~w ~w~n', [P, PR, PA, B])
           )),
    (   ball(free(C)) -> format('ball on the ground at ~w~n', [C]) ; true ),
    forall(ground(C0, I), format('  item on the ground: ~w at ~w~n', [I, C0])),
    forall(member(P, [you,h1,h2]), (score(P,S), role(P,R), inventory(P,Inv),
        ( magnet(P, MN) -> format('  ~w (~w) ~w pts  bag ~w  magnet ~w~n', [P,R,S,Inv,MN])
        ; format('  ~w (~w) ~w pts  bag ~w~n', [P,R,S,Inv]) ))),
    turn(T), max_turn(M),
    format('--- turn ~w / ~w~n', [T, M]).

% ------------------------------------------------------------------ items
item_kind(golden).
item_kind(boots).
item_kind(feint).
item_kind(magnet).
item_kind(spring).
item_life(6).                        % an unused item lives 6 turns in the player's bag

% Stepping onto a cell collects an item automatically (costs no action)
auto_item(P, To) :-
    ground(To, Item), !,
    (   P == you
    ->  inventory(you, Inv), length(Inv, N),
        item_life(L),
        (   N < 2
        ->  retract(ground(To, Item)),
            append(Inv, [Item-L], New),
            retract(inventory(you, _)), assertz(inventory(you, New)),
            N1 is N+1,
            format('  ~w picked up ~w (bag ~w/2).~n', [P, Item, N1])
        ;   format('  ~w bag is full, ~w left on the floor.~n', [P, Item]) )
    ;   (   pending(P, _)                       % AI keeps a single slot: use it before taking another
        ->  true
        ;   retract(ground(To, Item)), assertz(pending(P, Item)),
            format('  ~w picked up ~w (to be used next turn).~n', [P, Item]) ) ).
auto_item(_, _).

% The bag ages by one turn per round
tick_items :-
    inventory(you, Inv),
    findall(I-L1, (member(I-L, Inv), L1 is L-1, L1 > 0), New),
    length(Inv, A), length(New, B), ( A > B -> format('  an item in the bag expired.~n') ; true ),
    retract(inventory(you, _)), assertz(inventory(you, New)).

consume(P, Item) :-
    inventory(P, Inv), select(Item-_, Inv, Rest), !,
    retract(inventory(P, _)), assertz(inventory(P, Rest)).
consume(_, _).

% ------------------------------------------------------------------ actions
monkey_of(M) :- role(M, monkey).
humans(Hs) :- findall(P, role(P, human), Hs).

% Is a pass intercepted? A monkey on the midpoint (or on the landing cell) blocks it
% --- interception zone (E2) ---------------------------------------------
% A defender can reach the ball anywhere on the narrowest part of its flight:
% the midpoint of a 2-cell pass plus the two cells beside it, or - for a 1-cell
% hand-off - the landing cell plus the cells it shares with the thrower.
%   (2,2) -> (1,1):  {1-1, 1-2, 2-1}
%   (2,2) -> (4,2):  {3-2, 3-1, 3-3}
intercept_cells(From, To, Cells) :-
    From = FR-FC, To = TR-TC,
    DR is TR-FR, DC is TC-FC,
    (   max(abs(DR), abs(DC)) =:= 1
    ->  findall(C, (cell_adj4(From, C), cell_adj4(To, C)), Common),
        Cells = [To|Common]
    ;   MR is (FR+TR)//2, MC is (FC+TC)//2,
        UR is sign(DR), UC is sign(DC),
        P1R is MR - UC, P1C is MC + UR,
        P2R is MR + UC, P2C is MC - UR,
        Cells = [MR-MC, P1R-P1C, P2R-P2C]
    ).

zone_blocked(From, To) :-
    intercept_cells(From, To, Cells),
    monkey_of(M), pos(M, MP),
    member(MP, Cells).

air_blocked(From, To) :-
    midpoint(From, To, Mid),
    pos(M, Mid), role(M, monkey).
air_blocked(_From, To) :-                     % the landing cell is exactly the monkey's cell
    pos(M, To), role(M, monkey).

% A 2-cell throw is blocked anywhere on its interception zone (midpoint, landing
% cell, or either side cell). A 1-cell hand-off has no flight path and is never
% intercepted; the UI and the rules both assume this.
blocked_pass(From, To) :-
    \+ handoff_target(From, To),
    ( air_blocked(From, To) ; zone_blocked(From, To) ).

% Perform one pass: returns intercepted / delivered / loose
do_pass(From, To, Result) :-
    ball(held(P)), pos(P, From),
    % The interception test has to run while the ball is still in hand:
    % press_blocked/1 looks the thrower up through ball(held(P)).
    (   blocked_pass(From, To), \+ feint(P) -> Blown = yes ; Blown = no ),
    retract(ball(_)),
    (   Blown == yes
    ->  monkey_of(M),
        add_score(M),                     % score the steal while M is still the monkey
        retractall(role(M,_)), assertz(role(M, human)),
        retractall(role(P,_)), assertz(role(P, monkey)),   % the thrower blunders, not the last toucher
        retractall(plan(_,_)),                            % every plan is void after a swap
        retractall(plan_goal(_,_)), retractall(last_pass(_,_)),
        retractall(last_touch(_)), assertz(last_touch(M)),
        assertz(ball(held(M))),
        format('  Intercepted! ~w becomes human, ~w becomes monkey.~n', [M, P]),
        Result = intercepted
    ;   ( pos(Q, To), Q \== P, role(Q, human)
        ->  retractall(ball(_)), assertz(ball(held(Q))),
            retractall(last_touch(_)), assertz(last_touch(P)),
            format('  ~w caught the ball.~n', [Q]),
            (   last_pass(Q, P)
            ->  format('  back-pass: ~w gets no point for throwing straight back.~n', [P])
            ;   add_score(P) ),
            retractall(last_pass(_,_)), assertz(last_pass(P, Q)),
            Result = delivered
        ;   assertz(ball(free(To))),
            retractall(last_touch(_)), assertz(last_touch(P)),
            retractall(last_pass(_,_)),
            format('  ball landed at ~w.~n', [To]), Result = loose )
    ),
    retractall(feint(P)),
    bump(Result).

take_free(P) :-
    ball(free(C)), pos(P, C), !,
    retractall(ball(_)), assertz(ball(held(P))),
    retractall(last_pass(_,_)),
    % Human picks it up -> he becomes last_touch; monkey picks it up -> keep last_touch (it swaps with the thrower)
    (   role(P, human) -> retractall(last_touch(_)), assertz(last_touch(P)) ; true ),
    format('  ~w picked up the ball.~n', [P]),
    add_score(P).                                   % the picker scores +1
take_free(_).

% A monkey that takes the ball swaps roles
if_monkey_takes(P) :-
    ball(held(P)), role(P, monkey), !,
    retract(role(P, _)), assertz(role(P, human)),
    ( last_touch(L) -> true ; L = P ),
    retractall(role(L,_)), assertz(role(L, monkey)),
    retractall(last_touch(_)), assertz(last_touch(P)),
    format('  ~w stole the ball! ~w becomes monkey.~n', [P, L]).
if_monkey_takes(_).

bump(K) :- ( retract(stat(K,N)) -> N1 is N+1 ; N1 = 1 ), assertz(stat(K,N1)).

add_score_n(_, 0) :- !.
add_score_n(P, K) :- add_score(P), K1 is K-1, add_score_n(P, K1).

add_score(P) :-
    retract(score(P, N)), !, N1 is N+1, assertz(score(P, N1)),

    ( role(P, monkey) -> bump(score_monkey) ; bump(score_human) ),
    ( win_score(Lim), N1 >= Lim -> format('  ~w reached ~w points - game over.~n', [P, N1])
    ; format('  ~w scores (~w).~n', [P, N1]) ).

% ------------------------------------------------------------------ the player
legal_player_move(To) :-
    pos(you, From), role(you, monkey), cell_adj8(From, To), \+ agent_at(To).
legal_player_move(To) :-
    pos(you, From), role(you, human), cell_adj4(From, To), \+ agent_at(To).

do_move(P, To) :-
    retract(pos(P, _)), assertz(pos(P, To)),
    arrive(P, To).

% Everything that happens when an agent steps onto a cell:
% pick up a loose ball (that scores), swap roles if a monkey took it, collect an item.
arrive(P, C) :-
    take_free(P),
    if_monkey_takes(P),
    auto_item(P, C),
    magnet_step(P, C).

cmd(move(R,C)) :-
    (   legal_player_move(R-C)
    ->  do_move(you, R-C), format('You moved to ~w/~w.~n', [R,C])
    ;   format('Cannot move there (monkey moves 8 ways, humans 4).~n'), fail ).

% Waiting is a real action: it costs the turn, and that is what lets the
% monkey sit on a passing line instead of being forced to step off it.
cmd(wait) :-
    format('You wait and hold your ground.~n').

cmd(pass(R,C)) :-
    (   role(you, monkey)
    ->  format('The monkey cannot pass - it can only chase and intercept.~n'), fail
    ;   ball(held(you)), pos(you, From), legal_pass(From, R-C)
    ->  do_pass(From, R-C, _Res), true
    ;   format('Cannot pass: no ball in hand, or the target is not a legal throw.~n'), fail ).

% Missing argument: only warn, do not consume the item
cmd(use(boots)) :-
    format('Boots need a target: use(boots,R,C). (item not consumed)~n'), fail.
cmd(use(spring)) :-
    format('Spring needs a target: use(spring,R,C). (item not consumed)~n'), fail.

cmd(use(Item)) :-
    Item \== boots, Item \== spring,   % these two need a target cell (own clauses)
    (   inventory(you, Inv), select(Item-_, Inv, Rest)
    ->  retract(inventory(you, _)), assertz(inventory(you, Rest)),
        use_item(you, Item)
    ;   format('No ~w in the bag.~n', [Item]), fail ).

cmd(use(boots, R, C)) :-
    (   inventory(you, Inv), select(boots-_, Inv, Rest)
    ->  (   legal_boot_move(you, R-C)
        ->  retract(inventory(you, _)), assertz(inventory(you, Rest)),
            do_move(you, R-C),
            format('  You put on the boots and moved to ~w/~w.~n', [R, C])
        ;   format('Boots only move 2 cells in a straight line, and the path must be clear.~n'), fail )
    ;   format('No boots in the bag.~n'), fail ).

cmd(use(spring, R, C)) :-
    (   inventory(you, Inv), select(spring-_, Inv, Rest)
    ->  (   legal_spring_move(you, R-C)
        ->  retract(inventory(you, _)), assertz(inventory(you, Rest)),
            do_move(you, R-C),
            format('  You used the spring and jumped to ~w/~w.~n', [R, C])
        ;   format('The spring jumps 1 or 2 cells in any direction to an empty cell (it may leap over other pieces).~n'), fail )
    ;   format('No spring in the bag.~n'), fail ).

cmd(Other) :-
    format('Unknown command: ~w (available: move/pass/use/quit)~n', [Other]), fail.

use_item(P, golden) :-
    add_score_n(P, 2), format('  ~w used the golden ball: +2.~n', [P]).
use_item(P, feint) :-
    retractall(feint(P)), assertz(feint(P)),
    format('  ~w used a feint: the next pass cannot be intercepted.~n', [P]).
use_item(P, boots) :-
    format('  ~w boots need a target cell: use(boots, R, C).~n', [P]).
use_item(P, spring) :-
    format('  ~w spring needs a target cell: use(spring, R, C).~n', [P]).
use_item(P, magnet) :-
    retractall(magnet(P, _)), assertz(magnet(P, 2)),
    format('  ~w used a magnet: the next 2 steps pull in items and a loose ball from the 8 surrounding cells.~n', [P]).
use_item(_, _).

% Boots: two cells in a straight line, the middle cell must be free.
% Both steps must go in the same direction: From, M and T must be collinear
% (an L-shaped two-step move was accepted before, against the documented rule).
legal_boot_move(P, T) :-
    pos(P, From),
    ( role(P, monkey) -> cell_adj8(From, M), cell_adj8(M, T)
    ; cell_adj4(From, M), cell_adj4(M, T) ),
    From = R0-C0, M = R1-C1, T = R2-C2,
    2 * R1 =:= R0 + R2, 2 * C1 =:= C0 + C2,
    \+ agent_at(M), \+ agent_at(T), T \== From.

% Spring: jump 1 or 2 cells in any direction (Chebyshev distance), landing on an
% empty cell; pieces in between are simply leapt over.
legal_spring_move(P, T) :-
    pos(P, From), board_cell(T), From \== T, cdist(From, T, D), D >= 1, D =< 2,
    \+ agent_at(T).

% ---- magnet -------------------------------------------------------------
% While magnet(P, N) holds, each of P's next N steps pulls every item in the
% 8 surrounding cells into P's bag (up to the bag / slot limit) and also pulls
% in a loose ball, which is picked up normally (so it scores +1 and, for a
% monkey, swaps roles exactly like stepping on the ball).
magnet_left(P, N) :- ( magnet(P, N) -> true ; N = 0 ).

magnet_step(P, C) :-
    magnet(P, N), N > 0, !,
    magnet_pull(P, C),
    N1 is N - 1,
    retractall(magnet(P, _)),
    (   N1 > 0
    ->  assertz(magnet(P, N1)),
        format('  ~w''s magnet will pull once more on the next step.~n', [P])
    ;   format('  ~w''s magnet is spent.~n', [P]) ).
magnet_step(_, _).

magnet_can_take(P) :-
    (   P == you
    ->  inventory(you, Inv), length(Inv, N), N < 2
    ;   \+ pending(P, _) ).

magnet_pull(P, C) :-
    % loose ball in the 8 neighbours
    (   ball(free(BC)), cdist(BC, C, 1)
    ->  retractall(ball(_)), assertz(ball(free(C))),
        format('  ~w''s magnet pulled the loose ball from ~w.~n', [P, BC]),
        take_free(P), if_monkey_takes(P)
    ;   true ),
    % ground items in the 8 neighbours, row-major for reproducibility
    findall(C2-It, (ground(C2, It), cdist(C2, C, 1)), L0),
    sort(L0, L),
    forall(member(C2-It, L), magnet_take_item(P, C, C2, It)).

magnet_take_item(P, C, C2, It) :-
    magnet_can_take(P), !,
    retract(ground(C2, It)),
    assertz(ground(C, It)),
    format('  ~w''s magnet pulled ~w from ~w.~n', [P, It, C2]),
    auto_item(P, C).
magnet_take_item(_, _, _, _).

% ------------------------------------------------------------------ AI
% Every AI decision is split the same way: Prolog picks the GOAL from the
% current state, the PDDL planner finds the ROUTE, and plan/2 keeps the
% remaining steps so a plan is reused across turns until a precondition or the
% goal itself stops holding.

% A stored plan step is executed only when its precondition still holds.
valid_action(P, move(A, FA, TA)) :-
    atom_to_cell(FA, F), atom_to_cell(TA, T),
    A == P, pos(A, F),
    ( role(P, monkey) -> cell_adj8(F, T) ; cell_adj4(F, T) ),
    \+ agent_at(T).
valid_action(P, pass(A, FA, TA)) :-
    atom_to_cell(FA, F), atom_to_cell(TA, T),
    A == P, ball(held(A)), pos(A, F), safe_pass(F, T).

% ---- holder --------------------------------------------------------------
% The holder aims for the teammate's cell, so the planner has to walk into
% passing range and throw (move* + pass) instead of only making a 1-step pass.
% If that teammate was the one who just threw to the holder, a straight return
% scores nothing (back-pass rule); the goal then falls back to the safe empty
% cell farthest from the monkey.
holder_goal(P, Here, Goal) :-
    ball(held(P)),
    (   pos(Q, Goal), Q \== P, role(Q, human), \+ last_pass(Q, P)
    ->  true
    ;   best_pass(P, Here, Goal)
    ).

best_pass(P, Here, To) :-
    monkey_of(M), pos(M, MP),
    findall(K-D-T, (safe_pass(Here, T), T \== Here,
                    (   pos(Q, T), Q \== M, role(Q, human), \+ last_pass(Q, P)
                    ->  K = 1
                    ;   \+ agent_at(T) -> K = 0
                    ;   K = -1
                    ),
                    dist(T, MP, D)), L),
    L \== [],
    sort(0, @>=, L, [K-_-To|_]),
    K >= 0.

ai_holds(P) :-
    pos(P, Here),
    (   plan(P, [Act|Rest])
    ->  (   plan_goal(P, Goal), holder_goal(P, Here, Goal), valid_action(P, Act)
        ->  retractall(plan(P, _)),
            (   Rest == []
            ->  retractall(plan_goal(P, _))
            ;   assertz(plan(P, Rest)) ),
            length(Rest, N),
            format('  ~w continues the plan (~w steps left).~n', [P, N]),
            exec_action(P, Act)
        ;   format('  ~w plan obsolete, replanning.~n', [P]),
            retractall(plan(P, _)), retractall(plan_goal(P, _)),
            holder_replan(P, Here) )
    ;   retractall(plan_goal(P, _)),
        holder_replan(P, Here)
    ).

holder_replan(P, Here) :-
    (   holder_plan_step(P, Here, Goal, Actions, A0, Rs)
    ->  (   Rs == []
        ->  retractall(plan_goal(P, _))
        ;   assertz(plan(P, Rs)), assertz(plan_goal(P, Goal)) ),
        length(Actions, L),
        format('  ~w planned a ~w-step route towards ~w.~n', [P, L, Goal]),
        exec_action(P, A0)
    ;   (   risky_pass(P, Here)
        ->  true
        ;   ai_move_away(P) )
    ).

holder_plan_step(P, Here, Goal, [A0|Rs], A0, Rs) :-
    holder_goal(P, Here, Goal),
    plan_to(Here, Goal, Actions),
    Actions = [A0|Rs],
    valid_action(P, A0).

% No safe throw exists: the holder throws anyway to the empty cell farthest
% from the monkey. legal_pass only forbids landing on the monkey itself, so
% the throw may be intercepted - a plan going wrong, not a deadlock.
risky_pass(P, Here) :-
    ball(held(P)), pos(P, Here),
    monkey_of(M), pos(M, MP),
    findall(D-T, (legal_pass(Here, T), T \== Here, \+ agent_at(T),
                  dist(T, MP, D)), L),
    L \== [],
    sort(0, @>=, L, [_-To|_]),
    format('  ~w has no safe throw - forcing a pass to ~w.~n', [P, To]),
    do_pass(Here, To, _).

% Write the problem, call the planner, read the plan
plan_to(Here, Goal, Actions) :-
    problem_file(File),
    clear_soln(File),
    write_problem(File, Here, Goal),
    (   planner_exe(Exe),
        pddl_path('holder-domain.pddl', Dom),
        catch(run_pyperplan_soln(Exe, Dom, File, Actions0), E,
              ( planner_warn(E), Actions0 = [] ))
    ->  Actions = Actions0
    ;   Actions = [] ).

% A missing planner must not be silent: it would look like planning is
% happening when every agent has quietly fallen back to the greedy heuristic.
planner_warn(E) :-
    (   warned_planner
    ->  true
    ;   assertz(warned_planner),
        format('  [planner unavailable: ~w - greedy fallback from now on]~n', [E]) ).

atom_to_cell(A, R-C) :- atom_string(A, Str), split_string(Str, "_", "", ["c"|Parts]),
    Parts = [Rs, Cs], number_string(R, Rs), number_string(C, Cs).

exec_action(P, move(A, FA, TA)) :-
    atom_to_cell(FA, F), atom_to_cell(TA, T),
    pos(A, F), \+ agent_at(T), !,
    retract(pos(A, _)), assertz(pos(A, T)), arrive(P, T),
    format('  ~w moved to ~w (following the plan).~n', [A, T]).
exec_action(_, pass(A, FA, TA)) :-            % pass in holder-domain takes 3 arguments
    atom_to_cell(FA, F), atom_to_cell(TA, T),
    ball(held(A)), pos(A, F), !,
    do_pass(F, T, _).
exec_action(P, _) :-
    format('  ~w first step no longer applies, falling back to the heuristic.~n', [P]),
    ai_move_away(P).

% Free agent: a weighted trade-off between escaping the monkey and supporting the ball
%   monkey within 2 cells -> escape first (Wm=3, Wb=1)
%   otherwise             -> support first (Wm=1, Wb=3)
% A loose ball is worth walking to: the first human to reach it scores and gains
% possession. Only skip it when the monkey is closer and could snatch it.
ai_move_away(P) :-
    role(P, human), ball(free(B)), pos(P, Here), Here \== B,
    monkey_of(Mk), pos(Mk, MkPos),
    dist(Here, B, Db), dist(MkPos, B, Dm),
    (   Db =< Dm
    ;   Dm >= 2
    ),
    best_step(Here, B, 4, To),
    move_and_arrive(P, To).

% A teammate should get into passing range: walk towards the holder until the
% distance is 2, while staying at least 2 cells away from the monkey.
ai_move_away(P) :-
    role(P, human), ball(held(H)), H \== P,
    pos(P, Here), pos(H, HP), dist(Here, HP, D), D > 2,
    monkey_of(Mk), pos(Mk, MkPos),
    best_step(Here, HP, 4, To), dist(To, MkPos, Dm), Dm >= 2,
    move_and_arrive(P, To).

ai_move_away(P) :-
    pos(P, Here), monkey_of(Mk), pos(Mk, MkPos),
    ( team_target(TG) -> B = TG ; ball_pos(B) ),
    dist(Here, MkPos, Dh),
    ( Dh =< 2 -> Wm = 3, Wb = 1 ; Wm = 1, Wb = 3 ),
    findall(U-T, (cell_adj4(Here, T), \+ agent_at(T),
                  dist(T, MkPos, Dm), dist(T, B, Db),
                  U is Wm * Dm - Wb * Db), Pairs),
    (   Pairs = [] -> true
    ;   sort(0, @>=, Pairs, [_-T0|_]), move_and_arrive(P, T0) ).

move_and_arrive(P, T) :-
    retract(pos(P, _)), assertz(pos(P, T)), arrive(P, T),
    format('  ~w moved to ~w.~n', [P, T]).

ai_chase(P) :-
    pos(P, C), ball(free(C)), !,
    take_free(P), if_monkey_takes(P),
    format('  ~w picked up the ball under it.~n', [P]).
ai_chase(P) :-
    goal_cell(P, G), pos(P, Here),
    (   plan(P, [move(A, FA, TA)|Rest]), plan_goal(P, G), A == P,
        atom_to_cell(FA, F), atom_to_cell(TA, T), F == Here,
        cell_adj8(Here, T), \+ agent_at(T), !
    ->  retractall(plan(P, _)),
        (   Rest == []
        ->  retractall(plan_goal(P, _))
        ;   assertz(plan(P, Rest)) ),
        retract(pos(P, _)), assertz(pos(P, T)), auto_item(P, T),
        length(Rest, N2), format('  ~w continues the chaser plan (~w steps left).~n', [P, N2]),
        take_free(P), if_monkey_takes(P), magnet_step(P, T)
    ;   (   plan(P, _)
        ->  format('  ~w chaser plan obsolete (target moved), replanning.~n', [P])
        ;   true ),
        retractall(plan(P, _)), retractall(plan_goal(P, _)),
        (   plan_chase(P, Here, G, [move(_, _, TA0)|Rest])
        ->  atom_to_cell(TA0, T0),
            (   Rest == []
            ->  retractall(plan_goal(P, _))
            ;   assertz(plan(P, Rest)), assertz(plan_goal(P, G)) ),
            retract(pos(P, _)), assertz(pos(P, T0)), auto_item(P, T0),
            length(Rest, N3),
            format('  ~w follows the plan to ~w (~w steps left).~n', [P, T0, N3]),
            take_free(P), if_monkey_takes(P), magnet_step(P, T0)
        ;   ai_chase_greedy(P) )
    ).

plan_chase(P, Here, Goal, Plan) :-
    plan_route(P, 8, Here, Goal, Plan),
    length(Plan, L),
    format('  [chaser plan: ~w steps]~n', [L]).

% Generic route planner: mode 8 for the monkey, mode 4 for a human supporter.
% Reuses the chaser domain (move only); the problem file carries the edges, so
% the same action serves an 8-way chaser and a 4-way runner.
plan_route(P, Mode, Here, Goal, Plan) :-
    pddl_path('problem.pddl', File),
    clear_soln(File),
    write_mover_problem(File, Here, Goal, Mode),
    (   planner_exe(Exe), pddl_path('chaser-domain.pddl', Dom),
        catch(run_pyperplan_soln(Exe, Dom, File, Actions), E,
              ( planner_warn(E), Actions = [] )),
        Actions = [move(_, FA, TA)|_],
        atom_to_cell(FA, F), atom_to_cell(TA, T), F == Here,
        step_mode(Mode, Here, T), \+ agent_at(T)
    ->  relabel_plan(P, Actions, Plan)
    ;   fail ).

% The planner knows the chaser as m; rename its actions to the real agent before storing plan/2
relabel_plan(_, [], []).
relabel_plan(P, [move(_, F, T)|R], [move(P, F, T)|R2]) :- relabel_plan(P, R, R2).
relabel_plan(P, [A|R], [A|R2]) :- relabel_plan(P, R, R2).

ai_chase_greedy(P) :-
    goal_cell(P, G), pos(P, Here), dist(Here, G, D0),
    findall(D1-T, (cell_adj8(Here, T), \+ agent_at(T), dist(T, G, D1), D1 < D0), Pairs),
    (   Pairs = [] -> true
    ;   sort(0, @=<, Pairs, [_-T0|_]),
        retract(pos(P, _)), assertz(pos(P, T0)), auto_item(P, T0),
        format('  ~w chased towards ~w.~n', [P, T0]),
        take_free(P), if_monkey_takes(P), magnet_step(P, T0) ).

% Where the monkey wants to stand: the ball cell if the ball is loose, otherwise a free neighbour of the holder
% (it cannot stand on the holder, and a pass midpoint is always one of the holder's 8 neighbours)
goal_cell(Monkey, G) :-
    (   ball(free(G)) -> true
    ;   ball(held(H)), pos(H, HP), pos(Monkey, MP),
        findall(D-C, (cell_adj8(HP, C), \+ agent_at(C), cdist(MP, C, D)), L),
        L \== [], sort(0, @=<, L, [_-G|_])
    ).

clear_soln(File) :-
    atom_concat(File, '.soln', S),
    ( exists_file(S) -> catch(delete_file(S), _, true) ; true ).

% ---- off-ball human (supporter) -----------------------------------------
% The supporter also asks the planner for a route (4-way, chaser domain).
% Goals are coordinated in Prolog: stand on a cell the holder can safely pass
% to, chase a loose ball when the race is winnable, or run from the monkey.
ai_support(P) :-
    pos(P, Here),
    (   support_hold(P, Here)
    ->  format('  ~w holds position to receive the pass.~n', [P])
    ;   (   plan(P, [Act|Rest])
        ->  (   plan_goal(P, Goal), support_goal(P, Here, Goal), valid_action(P, Act)
            ->  retractall(plan(P, _)),
                (   Rest == []
                ->  retractall(plan_goal(P, _))
                ;   assertz(plan(P, Rest)) ),
                length(Rest, N),
                format('  ~w continues the support plan (~w steps left).~n', [P, N]),
                exec_action(P, Act)
            ;   format('  ~w support plan obsolete, replanning.~n', [P]),
                retractall(plan(P, _)), retractall(plan_goal(P, _)),
                support_replan(P, Here) )
        ;   retractall(plan_goal(P, _)),
            support_replan(P, Here) )
    ).

support_replan(P, Here) :-
    (   support_goal(P, Here, Goal),
        plan_route(P, 4, Here, Goal, [Act0|Rs]),
        valid_action(P, Act0)
    ->  (   Rs == []
        ->  retractall(plan_goal(P, _))
        ;   assertz(plan(P, Rs)), assertz(plan_goal(P, Goal)) ),
        length([Act0|Rs], L),
        format('  ~w planned a ~w-step support route towards ~w.~n', [P, L, Goal]),
        exec_action(P, Act0)
    ;   ai_move_away(P)
    ).

% Stay put when the holder can already throw a safe pass to this cell, or when
% the holder's stored plan is already walking towards this very cell: moving
% would only make the holder's plan obsolete.
support_hold(P, Here) :-
    ball(held(H)), H \== P, pos(H, HP),
    (   safe_pass(HP, Here)
    ;   plan(H, _), plan_goal(H, Here)
    ).

support_goal(P, Here, Goal) :-
    (   ball(free(B)), Here \== B,
        monkey_of(Mk), pos(Mk, MP), dist(Here, B, Db), dist(MP, B, Dm),
        (   Db =< Dm
        ;   Dm >= 2
        )
    ->  Goal = B
    ;   ball(held(H)), H \== P, pos(H, HP),
        monkey_of(Mk), pos(Mk, MP),
        findall(Score-C, (board_cell(C), C \== Here, \+ agent_at(C),
                          safe_pass(HP, C),
                          dist(C, MP, Dm), dist(Here, C, Dh),
                          Score is 2*Dm - Dh), L),
        L \== [],
        sort(0, @>=, L, [_-Goal|_])
    ;   team_target(Goal)
    ;   monkey_of(Mk), pos(Mk, MP),
        findall(D-C, (board_cell(C), C \== Here, \+ agent_at(C), dist(C, MP, D), D >= 3), L),
        L \== [],
        sort(0, @>=, L, [_-Goal|_]) ).

ai_turn(P) :-
    pending(P, Item), !,
    retract(pending(P, Item)),
    use_pending(P, Item).
ai_turn(P) :-
    role(P, monkey), !, ai_chase(P).
ai_turn(P) :-
    ball(held(P)), !, ai_holds(P).
ai_turn(P) :-
    ai_support(P).

use_pending(P, golden) :-
    add_score_n(P, 2), format('  ~w used the golden ball: +2.~n', [P]).
use_pending(P, feint) :-
    retractall(feint(P)), assertz(feint(P)),
    format('  ~w used the feint.~n', [P]).
use_pending(P, boots) :-
    pos(P, _), monkey_of(Mk), pos(Mk, MP),
    findall(D-T, (legal_boot_move(P, T), dist(T, MP, D), \+ agent_at(T)), L),
    (   L = [] -> format('  ~w had nowhere to run with the boots.~n', [P])
    ;   sort(0, @>=, L, [_-To|_]),
        retract(pos(P, _)), assertz(pos(P, To)),
        format('  ~w used the boots and moved to ~w.~n', [P, To]),
        magnet_step(P, To) ).
use_pending(P, magnet) :-
    retractall(magnet(P, _)), assertz(magnet(P, 2)),
    format('  ~w used the magnet.~n', [P]).
use_pending(P, spring) :-
    pos(P, _), ball_pos(BP), monkey_of(Mk), pos(Mk, MP),
    findall(K-T, (legal_spring_move(P, T),
                  ( role(P, monkey) -> cdist(T, BP, K)
                  ; dist(T, MP, K) ), \+ agent_at(T)), L),
    (   L = [] -> format('  ~w had nowhere to jump with the spring.~n', [P])
    ;   (   role(P, monkey)
        ->  sort(0, @=<, L, [_-(ToR-ToC)|_])     % monkey: closest to the ball
        ;   sort(0, @>=, L, [_-(ToR-ToC)|_])     % human: farthest from the monkey
        ),
        retract(pos(P, _)), assertz(pos(P, ToR-ToC)),
        format('  ~w used the spring and jumped to ~w.~n', [P, ToR-ToC]),
        arrive(P, ToR-ToC) ).
use_pending(P, _) :- format('  ~w consumed an unknown item.~n', [P]).

% One closing line, printed once, when the game ends
report_result :-
    (   finished(win)
    ->  win_score(W), format('*** You win: first to ~w points.~n', [W])
    ;   finished(lose)
    ->  (   end_winner(P)
        ->  win_score(W), format('*** ~w reached ~w points first - you lose.~n', [P, W])
        ;   format('*** Out of turns - nobody reached the target.~n') )
    ;   true ).

% ------------------------------------------------------------------ main loop
turn_tick :- tick_items, retract(turn(T)), T1 is T+1, assertz(turn(T1)).

agent_at(C) :- pos(_, C).

occupied_cell(C) :- pos(_, C).
occupied_cell(C) :- ball(free(C)).
occupied_cell(C) :- ground(C, _).

maybe_spawn :-
    turn(T), ( T mod 3 =:= 0 -> spawn_item ; true ).

spawn_item :-
    findall(C, ground(C, _), Gs), length(Gs, N), N < 2, !,
    findall(C, (board_cell(C), \+ occupied_cell(C)), Free),
    (   Free = []
    ->  true
    ;   random_member(C, Free),
        findall(K, item_kind(K), Ks), random_member(Item, Ks),
        assertz(ground(C, Item)),
        format('  An item appeared: ~w at ~w.~n', [Item, C]) ).
spawn_item.

% Who ended the game? Decided ONCE and remembered, so that finished/1 and
% winner/1 can never disagree. Highest score wins; a tie is a coin flip.
check_end :-
    (   end_winner(_)
    ->  true
    ;   win_score(Lim),
        findall(S-P, (score(P, S), S >= Lim), L), L \== [],
        msort(L, Sorted), last(Sorted, Max-_),          % Max = the highest qualifying score
        findall(P, member(Max-P, L), Top),              % everyone who reached it
        random_member(W, Top),                          % tie -> random, not alphabetical
        assertz(end_winner(W))
    ).

winner(W) :- check_end, end_winner(W).

finished(win)  :- check_end, end_winner(you).
finished(lose) :- check_end, end_winner(W), W \== you.
finished(lose) :- turn(T), max_turn(M), T > M.

team_goal_setup :-
    (   role(you, monkey),
        monkey_of(M), pos(M, MP),
        findall(D-G, (board_cell(G), dist(G, MP, D), D >= 3), L), L \== []
    ->  sort(0, @>=, L, [_-G0|_]),
        retractall(team_target(_)), assertz(team_target(G0))
    ;   retractall(team_target(_)) ).

% A turn only advances after a successful player action: bad commands cost nothing
play_turn(Cmd) :-
    (   ground(Cmd)
    ->  (   cmd(Cmd)
        ->  maybe_spawn, team_goal_setup,
            call_step(you),                      % the player's own action is complete
            (   finished(_)                       % that action ended the game
            ->  report_result
            ;   players(Ps),
                forall(member(P, Ps),
                       (P \== you -> (ai_turn(P), call_step(P)) ; true)),
                turn_tick,
                ( finished(_) -> report_result ; true ) )
        ;   format('That command did nothing; the turn was not advanced.~n') )
    ;   format('Unbound variables in the command (e.g. move(R,C)): ~w~n', [Cmd]) ).

% Observer hook: the web layer asserts step_hook/1 to snapshot the state after
% each character acts (you -> h1 -> h2). It prints nothing and has no clauses
% in terminal mode, so every log line and the transcript stay exactly as before.
call_step(Label) :- catch(( step_hook(Label) -> true ; true ), _, true).

loop :-
    (   finished(win)  -> show, win_score(Lim), format('~n*** You win: first to ~w points.~n', [Lim])
    ;   finished(lose) -> show,
        (   end_winner(W) -> win_score(Lim),
            format('~n*** ~w reached ~w points first - you lose.~n', [W, Lim])
        ;   format('~n*** Out of turns - nobody reached the target.~n') )
    ;   show, format('~nCommand: move(R,C) | pass(R,C) | use(Item) | quit.~n'),
        read_command(Cmd),
        (   Cmd == quit -> true
        ;   catch(play_turn(Cmd), E, (print_message(error, E), true)), loop )
    ).

% Accept both "move(2,3)" and "move(2,3)." at the terminal prompt.
read_command(Cmd) :-
    read_line_to_string(user_input, Line),
    (   Line == end_of_file
    ->  Cmd = quit
    ;   normalize_space(string(Text), Line),
        (   Text == ""
        ->  read_command(Cmd)
        ;   (   sub_string(Text, _, _, _, ".") -> T = Text ; string_concat(Text, ".", T) ),
            catch(term_string(Cmd, T), _, (format('Cannot parse that command.~n'), fail))
        )
    ).

instructions :-
    format('~n=== Monkey in the Middle ===~n'),
    format('Three players around one ball. The monkey cannot pass;~n'),
    format('a completed pass scores +1, an interception scores +1 for the monkey and swaps roles.~n~n'),
    format('Commands:~n'),
    format('  move(R,C)      move one cell (humans 4 ways, monkey 8 ways)
  wait           stay where you are and let the others move~n'),
    format('  pass(R,C)      throw 2 cells (straight or diagonal); target may be empty or a player~n'),
    format('  items and the ball are collected automatically when you step on them~n'),
    format('  use(golden)    golden ball: +2 points~n'),
    format('  use(feint)     feint: the next pass cannot be intercepted~n'),
    format('  use(magnet)    magnet: the next 2 steps pull in items and a loose ball from the 8 surrounding cells~n'),
    format('  use(boots,R,C) boots: move 2 cells in a straight line~n'),
    format('  use(spring,R,C) spring: jump 1 or 2 cells in any direction to an empty cell~n'),
    format('  Items on the floor are collected automatically; the bag holds 2; unused items expire in 6 turns~n'),
    format('  Passing straight back to the player who just threw to you scores nothing.~n'),
    format('  quit.          end the game~n~n'),
    win_score(Lim), max_turn(M),
    format('Win: be first to ~w points. Lose: an opponent reaches ~w, or you exceed ~w turns.~n', [Lim, Lim, M]),
    format('Reminder: the monkey can pick a pass off anywhere on the narrowest part of its flight - the midpoint and the two cells beside it.~n~n').

start :- init, instructions, loop.

% ------------------------------------------------------------------ test entry points
demo(Cmds) :- init, demo_(Cmds).

demo_([]) :- show, report.
demo_([C|Cs]) :- ( finished(_) -> show, report
                 ; format('~n> ~w~n', [C]),
                   catch(play_turn(C), E, (print_message(error,E), true)),
                   demo_(Cs) ).

report :-
    (   finished(win) -> format('Result: win~n')
    ;   win_score(W), ( score(h1, S1), S1 >= W ; score(h2, S2), S2 >= W )
    ->  format('Result: loss (an opponent reached ~w points)~n', [W])
    ;   turn(T), max_turn(M), T > M
    ->  format('Result: loss (out of turns)~n')
    ;   format('Result: not finished~n') ).

% ------------------------------------------------------------------ PDDL output
% Planner executable: environment variable > known local paths > pyperplan on PATH
%   On another machine set PYPERPLAN_EXE, or make sure pyperplan is on PATH
planner_exe(Exe) :-
    (   getenv('PYPERPLAN_EXE', Env), Env \== '', exists_file(Env) -> Exe = Env
    ;   expand_file_name('~/.jc4002-venv/bin/pyperplan', [Ven]), exists_file(Ven) -> Exe = Ven
    ;   exists_file('C:/Users/21006/AppData/Local/Programs/Python/Python313/Scripts/pyperplan.exe')
    ->  Exe = 'C:/Users/21006/AppData/Local/Programs/Python/Python313/Scripts/pyperplan.exe'
    ;   Exe = pyperplan ).
problem_file(P) :- pddl_path('problem.pddl', P).

cell_atom(R-C, A) :- format(atom(A), 'c_~w_~w', [R, C]).

% ---- Holder: the ball is modelled as an object, so the plan is usually one throw
% The project folder is cloud-synced, so a file may be locked for a moment.
% Retry the open instead of failing the whole planning round.
open_wait(File, Mode, S) :- open_wait(File, Mode, S, 8).
open_wait(File, Mode, S, N) :-
    (   catch(open(File, Mode, S), _, fail)
    ->  true
    ;   N > 1, sleep(0.05), N1 is N - 1, open_wait(File, Mode, S, N1)
    ).

write_problem(File, Here, Goal) :-
    setup_call_cleanup(open_wait(File, write, S),
                       write_problem_into(S, Here, Goal),
                       close(S)).

write_problem_into(S, Here, Goal) :-
    ball(held(Who)),                  % whoever holds the ball is the agent in the problem
    in_board(Here), in_board(Goal),
    findall(A, (board_cell(C), cell_atom(C, A)), Cells),
    cell_atom(Here, HA), cell_atom(Goal, GA),
    findall(m(HA1,TA1), (board_cell(C1), cell_atom(C1,HA1), cell_adj4(C1,C2),
                          \+ agent_at(C2), cell_atom(C2,TA1)), Moves0),
    sort(Moves0, Moves),
    findall(p(PA1,PA2), (board_cell(C3), cell_atom(C3,PA1), safe_pass(C3,C4),
                         cell_atom(C4,PA2)), Passes0),
    sort(Passes0, Passes),
    format(S, '(define (problem holder-1)~n(:domain monkey)~n(:objects~n', []),
    forall(member(CA, Cells), format(S, '  ~w - cell~n', [CA])),
    format(S, '  ~w - agent~n)~n(:init~n', [Who]),
    format(S, '  (at ~w ~w)~n', [Who, HA]),
    format(S, '  (holds ~w)~n', [Who]),
    forall(member(m(Fm,Tm), Moves), format(S, '  (can-move ~w ~w)~n', [Fm, Tm])),
    forall(member(p(Pf,Pt), Passes), format(S, '  (can-pass ~w ~w)~n', [Pf, Pt])),
    format(S, ')~n', []),
    format(S, '(:goal (ball-at ~w))~n', [GA]),
    format(S, ')~n', []).

% ---- Mover: plans only its own route (8-way monkey or 4-way human supporter)
write_mover_problem(File, Here, Goal, Mode) :-
    setup_call_cleanup(open_wait(File, write, S),
                       write_mover_problem_into(S, Here, Goal, Mode),
                       close(S)).

write_mover_problem_into(S, Here, Goal, Mode) :-
    cell_atom(Here, HA), cell_atom(Goal, GA),
    findall(A, (board_cell(C), cell_atom(C, A)), Cells),
    findall(FA-TA, (board_cell(C1), cell_atom(C1,FA), step_mode(Mode, C1, C2),
                    \+ agent_at(C2), cell_atom(C2,TA)), Moves0),
    sort(Moves0, Moves),
    format(S, '(define (problem chaser-1)~n(:domain chaser)~n(:objects~n', []),
    forall(member(CA, Cells), format(S, '  ~w - cell~n', [CA])),
    format(S, '  m - agent~n)~n(:init~n', []),
    format(S, '  (at m ~w)~n', [HA]),
    forall(member(FA-TA, Moves), format(S, '  (can-move ~w ~w)~n', [FA, TA])),
    format(S, ')~n(:goal (at m ~w))~n)~n', [GA]).

% ------------------------------------------------------------------ self test
% Play N random legal turns; we only care that nothing crashes and the game ends
selftest(N) :- init, selftest_(N).

selftest_(0) :- !, finish_line.
selftest_(N) :-
    (   finished(_) -> finish_line
    ;   random_cmd(C),
        ( catch(play_turn(C), E, (print_message(error, E), true)) -> true
        ; format('  [skipped ~w]~n', [C]) ),
        N1 is N-1, selftest_(N1) ).

finish_line :- show, report.

random_cmd(C) :-
    random(0, 100, R),
    (   inventory(you, Inv), select(Item-_, Inv, _), R < 40
    ->  (   Item == boots
        ->  findall(T, legal_boot_move(you, T), Ts),
            ( Ts \== [] -> random_member(T, Ts), T = R2-C2, C = use(boots, R2, C2)
            ; C = wait )
        ;   Item == spring
        ->  findall(T, legal_spring_move(you, T), Ts),
            ( Ts \== [] -> random_member(T, Ts), T = R2-C2, C = use(spring, R2, C2)
            ; C = wait )
        ;   C = use(Item) )
    ;   ball(held(you)), pos(you, From), findall(T, pass_target(From, T), Ts), Ts \== [], R < 60
    ->  random_member(T, Ts), T = R2-C2, C = pass(R2, C2)
    ;   pos(you, P), role(you, R0), ( R0 == monkey -> Q = 8 ; Q = 4 ),
        ( Q == 8 -> findall(T, cell_adj8(P, T), Ns) ; findall(T, cell_adj4(P, T), Ns) ),
        random_member(T, Ns), T = R3-C3, C = move(R3, C3) ).

% ==================================================================
%  Fairness simulation: all three roles share one policy and no planner is called
%  ?- sim(20).
% ==================================================================
ball_pos(C) :- ball(free(C)), !.
ball_pos(C) :- ball(held(P)), pos(P, C).

monkey_pos(C) :- role(M, monkey), pos(M, C).

pol(P) :-                       % standing on a golden ball -> take it
    pos(P, C), ground(C, golden), !,
    retract(ground(C, golden)),
    add_score_n(P, 2).
pol(P) :-                       % AI item slot: use whatever was picked up (mirrors the player bag)
    pending(P, Item), !,
    retract(pending(P, Item)),
    sim_use_item(P, Item).
pol(P) :-                       % golden ball in the bag -> spend it
    inventory(P, Inv), select(golden-_, Inv, Rest), !,
    retract(inventory(P, _)), assertz(inventory(P, Rest)),
    add_score_n(P, 2).
pol(P) :-                       % magnet in the bag -> activate it
    inventory(P, Inv), select(magnet-_, Inv, Rest), !,
    retract(inventory(P, _)), assertz(inventory(P, Rest)),
    sim_use_item(P, magnet).
pol(P) :-                       % feint in the bag -> arm it
    inventory(P, Inv), select(feint-_, Inv, Rest), !,
    retract(inventory(P, _)), assertz(inventory(P, Rest)),
    sim_use_item(P, feint).
pol(P) :-                       % spring in the bag -> jump
    inventory(P, Inv), select(spring-_, Inv, Rest), !,
    retract(inventory(P, _)), assertz(inventory(P, Rest)),
    sim_use_item(P, spring).
pol(P) :-                       % boots in the bag -> run
    inventory(P, Inv), select(boots-_, Inv, Rest), !,
    retract(inventory(P, _)), assertz(inventory(P, Rest)),
    sim_use_item(P, boots).
pol(P) :-                       % a golden ball nearby and room in the bag -> go and get it
    inventory(P, Inv), length(Inv, N), N < 2,
    pos(P, Here),
    findall(D-C, (ground(C, golden), dist(Here, C, D), D =< 4), L), L \== [],
    sort(0, @=<, L, [_-Target|_]),
    seek_step(P, Target, To), move_raw(P, To).

pol(P) :- role(P, monkey), !, chase_fast(P).
pol(P) :- ball(held(P)), !, holder_fast(P).
pol(P) :- support_fast(P).

chase_fast(P) :-
    ball_pos(T), pos(P, Here), best_step(Here, T, 8, To), move_raw(P, To),
    ( ball(free(To)) -> take_free(P), if_monkey_takes(P) ; true ).

holder_fast(P) :-
    pos(P, Here),
    best_pass(P, Here, T0), !, do_pass(Here, T0, _).
holder_fast(P) :-
    pos(P, Here), monkey_pos(MP), best_step(Here, MP, 4, To), move_raw(P, To).

support_fast(P) :-
    ball_pos(B), pos(P, Here), Here \== B, !,
    monkey_pos(MP), dist(Here, MP, Dh),
    ( Dh =< 2 -> Wm = 3, Wb = 1 ; Wm = 1, Wb = 3 ),
    findall(U-T, (cell_adj4(Here, T), \+ agent_at(T),
                  dist(T, MP, Dm), dist(T, B, Db), U is Wm*Dm - Wb*Db), L),
    (   L = [] -> true
    ;   sort(0, @>=, L, [_-To|_]),
        move_raw(P, To), take_free(P), if_monkey_takes(P) ).
support_fast(_).

% ---- helpers kept outside pol to avoid discontiguous warnings
sim_use_item(P, golden) :- add_score_n(P, 2).
sim_use_item(P, feint) :- retractall(feint(P)), assertz(feint(P)).
sim_use_item(P, magnet) :- retractall(magnet(P, _)), assertz(magnet(P, 2)).
sim_use_item(P, boots) :-
    monkey_pos(MP),
    findall(D-T, (legal_boot_move(P, T), dist(T, MP, D)), L),
    (   L = [] -> true
    ;   sort(0, @>=, L, [_-To|_]), move_raw(P, To),
        ( ball(free(To)) -> take_free(P), if_monkey_takes(P) ; true ) ).
sim_use_item(P, spring) :-
    ball_pos(BP), monkey_pos(MP),
    findall(K-T, (legal_spring_move(P, T),
                  ( role(P, monkey) -> cdist(T, BP, K) ; dist(T, MP, K) )), L),
    (   L = [] -> true
    ;   (   role(P, monkey) -> sort(0, @=<, L, [_-(ToR-ToC)|_])
        ;   sort(0, @>=, L, [_-(ToR-ToC)|_]) ),
        move_raw(P, ToR-ToC),
        ( ball(free(ToR-ToC)) -> take_free(P), if_monkey_takes(P) ; true ) ).
sim_use_item(_, _).

seek_step(P, Target, To) :-
    pos(P, Here), dist(Here, Target, D0),
    (   role(P, monkey) -> findall(T, cell_adj8(Here, T), Ns)
    ;   findall(T, cell_adj4(Here, T), Ns) ),
    findall(D-T, (member(T, Ns), \+ agent_at(T), dist(T, Target, D), (D < D0 ; D =:= 0)), Cands),
    Cands \== [],
    sort(0, @=<, Cands, [_-To|_]).

best_step(From, Target, N, To) :-
    findall(D-T, (step_from(From, N, T), \+ agent_at(T), dist(T, Target, D)), L),
    sort(0, @=<, L, [_-To|_]).

best_step_c(From, Target, N, To) :-          % Chebyshev distance for an 8-way mover
    findall(D-T, (step_from(From, N, T), \+ agent_at(T), cdist(T, Target, D)), L),
    sort(0, @=<, L, [_-To|_]).

step_from(P, 8, T) :- cell_adj8(P, T).
step_from(P, 4, T) :- cell_adj4(P, T).

move_raw(P, To) :- retract(pos(P, _)), assertz(pos(P, To)), auto_item(P, To), magnet_step(P, To).

init_sim(Start) :-
    retractall(stat(_,_)), retractall(ground(_,_)), retractall(inventory(_,_)),
    retractall(role(_,_)), retractall(pos(_,_)), retractall(score(_,_)),
    retractall(turn(_)), retractall(plan(_,_)), retractall(plan_goal(_,_)),
    retractall(team_target(_)), retractall(last_pass(_,_)),
    retractall(feint(_)), retractall(magnet(_,_)), retractall(pending(_,_)), retractall(end_winner(_)),
    retractall(ball(_)), retractall(last_touch(_)),
    forall(member(P, [you,h1,h2]), assertz(inventory(P, []))),
    % Same starting triangle as a real game
    random_permutation([2-5, 4-2, 6-5], [S1,S2,S3]),
    assertz(pos(you, S1)), assertz(pos(h1, S2)), assertz(pos(h2, S3)),
    assertz(score(you,0)), assertz(score(h1,0)), assertz(score(h2,0)),
    assertz(turn(1)),
    random_permutation([you,h1,h2], Order),
    select(Start, Order, Others),
    forall(member(O, Others), assertz(role(O, human))),
    assertz(role(Start, monkey)),
    % Start-up: the ball is held by one of the two humans; holder and monkey are randomised
    Others = [H|_],
    assertz(ball(held(H))), assertz(last_touch(H)).

% Winner: the highest score that reached the target, not simply the first match
play_all([]).
play_all([P|Ps]) :-
    (   pol(P) -> true ; format('  [~w cannot act]~n', [P]) ),
    play_all(Ps).

sim(N) :- format('game  start-monkey  winner  turns~n'), forall(between(1,N,I), one_sim(I)).

one_game(Start, W, T) :-
    random_between(1, 3, K),
    ( K =:= 1 -> Start = you ; K =:= 2 -> Start = h1 ; Start = h2 ),
    init_sim(Start), loop_sim(W, T).

one_sim(I) :-
    one_game(Start, W, T),
    ( stat(delivered,D)->true;D=0 ), ( stat(loose,Ls)->true;Ls=0 ), ( stat(intercepted,I0)->true;I0=0 ),
    format('~w   ~w      ~w     ~w    passes ~w (delivered ~w, loose ~w, intercepted ~w)~n', [I, Start, W, T, D+Ls+I0, D, Ls, I0]).

loop_sim(W, T) :-
    (   winner(W0) -> W = W0, turn(T)
    ;   turn(T0), max_turn(M), T0 > M -> W = none, T = T0
    ;   maybe_spawn,
        random_permutation([you,h1,h2], Order), play_all(Order),
        turn_tick,                       % same tick as a real turn: items age here too
        loop_sim(W, T) ).


% Summary: games per starting monkey x winner
count(X, L, N) :- findall(x, member(X, L), Xs), length(Xs, N).

simstat(N) :-
    findall(S-W-T, (between(1,N,_), one_game(S,W,T)), L),
    format('~nGames ~w~nstart\\winner   you   h1   h2  none   avg turns~n', [N]),
    forall(member(S0, [you,h1,h2]),
        ( findall(W, member(S0-W-_, L), Ws),
          findall(T, member(S0-_-T, L), Ts),
          sum_list(Ts, Sum), length(Ts, Cnt), Avg is Sum/Cnt,
          count(you,Ws,C1), count(h1,Ws,C2), count(h2,Ws,C3), count(none,Ws,C4),
          format('| ~w          ~w    ~w    ~w    ~w      ~1f~n', [S0,C1,C2,C3,C4,Avg]) )),
    findall(W, member(_-W-_, L), AllW),
    count(you,AllW,A1), count(h1,AllW,A2), count(h2,AllW,A3), count(none,AllW,A4),
    format('| total       ~w    ~w    ~w    ~w~n', [A1,A2,A3,A4]).


% ---- Fixed-length fairness test: play T turns and compare final scores ----
run_turns(0) :- !.
run_turns(K) :-
    maybe_spawn,
    random_permutation([you,h1,h2], Order),
    play_all(Order),
    turn_tick,
    K1 is K-1, run_turns(K1).

top_score(Mx) :-
    findall(P-S, score(P,S), L),
    sort(2, @>=, L, [Mx-S1, _-S2|_]),
    ( S1 =:= S2 -> Mx = tie ; true ).
top_score(Mx) :-
    findall(P-S, score(P,S), L), L = [_], L = [Mx-_].

simfixed(N, Turns) :-
    findall(S-Mx, (between(1,N,_), one_fixed(S,Mx,Turns)), L),
    format('~nGames ~w, each with ~w turns (~w actions per player)~n', [N, Turns, Turns//3]),
    format('start\\best-at-end   you   h1   h2   tie~n'),
    forall(member(S0, [you,h1,h2]),
        ( findall(Mx, member(S0-Mx, L), Ms),
          findall(you, member(you, Ms), A), length(A,C1),
          findall(h1, member(h1, Ms), B), length(B,C2),
          findall(h2, member(h2, Ms), C), length(C,C3),
          findall(tie, member(tie, Ms), D), length(D,C4),
          format('| ~w           ~w    ~w    ~w    ~w~n', [S0,C1,C2,C3,C4]) )),
    findall(Mx, member(_-Mx, L), All),
    findall(you, member(you, All), A2), length(A2,T1),
    findall(h1, member(h1, All), B2), length(B2,T2),
    findall(h2, member(h2, All), C2), length(C2,T3),
    findall(tie, member(tie, All), D2), length(D2,T4),
    format('| total          ~w    ~w    ~w    ~w~n', [T1,T2,T3,T4]).

one_fixed(Start, Mx, Turns) :-
    random_between(1, 3, K),
    ( K =:= 1 -> Start = you ; K =:= 2 -> Start = h1 ; Start = h2 ),
    init_sim(Start),
    run_turns(Turns),
    top_score(Mx).


% Role balance: points scored while human vs points scored while monkey
rolebal(N) :- rb(N, 0, 0, 0).
rb(0, H, M, T) :- !,
    Total is H + M,
    format('~nGames ~w: human points ~w, monkey points ~w, total ~w (per game ~1f)~n',
           [T, H, M, Total, Total/T]),
    ( Total > 0 -> Hp is 100*H/Total, Mp is 100*M/Total,
      format('Share: human ~1f%%  monkey ~1f%%~n', [Hp, Mp]) ; true ).
rb(N, H0, M0, T) :-
    one_game(_, _, _),
    ( stat(score_human, X) -> true ; X = 0 ),
    ( stat(score_monkey, Y) -> true ; Y = 0 ),
    H1 is H0 + X, M1 is M0 + Y, N1 is N - 1, T1 is T + 1,
    rb(N1, H1, M1, T1).

% Baseline: win rate grouped by the role the player started with
baseline(N) :- bl(N, 0, 0, 0, 0).
bl(0, GM, GW, HM, HW) :- !,
    ( GM > 0 -> GR is 100*GW/GM ; GR = 0 ),
    ( HM > 0 -> HR is 100*HW/HM ; HR = 0 ),
    format('~nPlayer started as monkey: ~w games, won ~w (~1f%%)~n', [GM, GW, GR]),
    format('Player started as human: ~w games, won ~w (~1f%%)~n', [HM, HW, HR]).
bl(N, GM, GW, HM, HW) :-
    one_game(Start, W, _),
    ( Start == you
    -> GM1 is GM+1, ( W == you -> GW1 is GW+1 ; GW1 = GW ), HM1 = HM, HW1 = HW
    ;  HM1 is HM+1, ( W == you -> HW1 is HW+1 ; HW1 = HW ), GM1 = GM, GW1 = GW ),
    N1 is N-1, bl(N1, GM1, GW1, HM1, HW1).
