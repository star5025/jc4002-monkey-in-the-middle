/* =====================================================================
   Monkey in the Middle — JC4002 group assignment prototype
   ---------------------------------------------------------------------
   规则（v1）
     · 7x7 无墙场地，三名角色：1 只猴 + 2 个人
     · 每回合：移动 1 格，或传球（球一次飞 2 格，横/纵/斜均可）
     · 传球路径的「中间格」若有猴 -> 被截
     · 球可以落到空格（落点制）；任何人走到该格即获得球
     · 猴接到球：与该球最后触球者互换身份
     · 玩家得分：玩家持球时成功传出一次（未被截）
     · 赢：3 分；输：超过 20 回合

   运行
     ?- [game].
     ?- start.          交互玩
     ?- demo([...]).    跑一串脚本命令（测试用）

   PDDL
     pddl/monkey-domain.pddl   // 移动 + 传球两个动作
     pddl/problem.pddl         // 每回合由 Prolog 重写
     规划器只负责「怎么走到目标格」，目标格由 Prolog 按局面挑
   ===================================================================== */

:- use_module(library(lists)).
:- use_module(library(random)).
:- use_module('pyperplan_runner.pl').

% 路径：以 game.pl 所在目录为基准，换机器/换工作目录也能跑
:- dynamic base_dir/1.
:- ( prolog_load_context(directory, D), assertz(base_dir(D)) ).
pddl_path(Name, Path) :- base_dir(D), atomic_list_concat([D, '/pddl/', Name], Path).


% ------------------------------------------------------------------ 状态
:- dynamic role/2, pos/2, ball/1, last_touch/1, score/2, turn/1, stat/2.

size(7).
max_turn(60).
win_score(5).

players([you, h1, h2]).

% ------------------------------------------------------------------ 几何
in_board(R-C) :- size(N), R >= 1, R =< N, C >= 1, C =< N.

% 枚举全部格子（in_board/1 要求两个参数已绑定，不能当生成器用）
board_cell(R-C) :- size(N), between(1,N,R), between(1,N,C).

dist(R1-C1, R2-C2, D) :- D is abs(R1-R2) + abs(C1-C2).

cell_adj4(R-C, R2-C2) :- member(DR, [-1,0,1]), member(DC, [-1,0,1]),
    (DR =\= 0 ; DC =\= 0), abs(DR) + abs(DC) =:= 1,
    R2 is R+DR, C2 is C+DC, in_board(R2-C2).

cell_adj8(R-C, R2-C2) :- member(DR, [-1,0,1]), member(DC, [-1,0,1]),
    (DR =\= 0 ; DC =\= 0),
    R2 is R+DR, C2 is C+DC, in_board(R2-C2).

% 递球：1 格横纵，只能给相邻的人（无中间格，不可截）
% 传球：两个轴各走 0 或 2 格，且不是原地
pass_vec(DR, DC) :- member(DR, [-2,0,2]), member(DC, [-2,0,2]),
    (DR =\= 0 ; DC =\= 0).

pass_target(R-C, R2-C2) :- pass_vec(DR, DC), R2 is R+DR, C2 is C+DC, in_board(R2-C2).

handoff_target(R-C, R2-C2) :-
    member(DR, [-1,0,1]), member(DC, [-1,0,1]), abs(DR)+abs(DC) =:= 1,
    R2 is R+DR, C2 is C+DC, in_board(R2-C2),
    pos(Q, R2-C2), role(Q, human).

% 合法传球：2 格（可截，可落空地）或 1 格递球给队友
legal_pass(From, To) :- handoff_target(From, To).
legal_pass(From, To) :- pass_target(From, To), \+ blocked_pass(From, To).

midpoint(R1-C1, R2-C2, Rm-Cm) :-
    Rm is (R1+R2)//2, Cm is (C1+C2)//2.

% ------------------------------------------------------------------ 初始化
init :-
    retractall(role(_,_)), retractall(pos(_,_)), retractall(ball(_)),
    retractall(last_touch(_)), retractall(score(_,_)), retractall(turn(_)),
    assertz(role(you, monkey)), assertz(role(h1, human)), assertz(role(h2, human)),
    % 三个座位随机分配给 A/B/C，避免"坐哪个位置"混进胜率
    random_permutation([2-4, 6-4, 4-2], [S1,S2,S3]),
    assertz(pos(you, S1)), assertz(pos(h1, S2)), assertz(pos(h2, S3)),
    assertz(ball(held(h1))), assertz(last_touch(h1)),
    assertz(score(you,0)), assertz(score(h1,0)), assertz(score(h2,0)),
    assertz(turn(1)).

% ------------------------------------------------------------------ 显示
marker_at(R, C, Ch) :-
    (   pos(P, R-C), role(P, monkey) -> Ch = 'M'
    ;   pos(P, R-C), role(P, human)  ->
        (   ball(held(P)) -> Ch = '*' ; Ch = 'h' )
    ;   ball(free(R-C)) -> Ch = 'o'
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
    findall(you-A, pos(you,A), YouPos), format('你 ~w~n', [YouPos]),
    forall(players(P), (P \== you -> (pos(P,PA), role(P,PR),
        ( ball(held(P)) -> B='持球' ; B='' ), format('  ~w ~w 在 ~w ~w~n',[P,PR,PA,B]) ; true))),
    (   ball(free(C)) -> format('球在地上 ~w~n', [C]) ; true ),
    forall(players(P), (score(P,S), role(P,R), format('  ~w（~w）~w 分~n', [P,R,S]))),
    turn(T), max_turn(M),
    format('--- 回合 ~w / ~w ~n', [T, M]).

% ------------------------------------------------------------------ 动作
monkey_of(M) :- role(M, monkey).
humans(Hs) :- findall(P, role(P, human), Hs).

% 传球是否被截：中间格有猴
blocked_pass(From, To) :-
    midpoint(From, To, Mid),
    pos(M, Mid), role(M, monkey).

% 执行一次传球：返回 intercepted / delivered
do_pass(From, To, Result) :-
    ball(held(P)), pos(P, From),
    retract(ball(_)),
    (   blocked_pass(From, To)
    ->  monkey_of(M), retract(pos(M, _)), assertz(pos(M, To)),
        retractall(role(M,_)), assertz(role(M, human)),
        ( last_touch(L) -> true ; L = P ),
        retractall(role(L,_)), assertz(role(L, monkey)),
        retractall(last_touch(_)), assertz(last_touch(M)),
        assertz(ball(held(M))),
        format('  球被截！~w 变人，~w 变猴。~n', [M, L]),
        add_score(M),                     % 抢断也算一个得分事件
        Result = intercepted
    ;   ( pos(Q, To), Q \== P, role(Q, human)
        ->  retractall(ball(_)), assertz(ball(held(Q))),
            retractall(last_touch(_)), assertz(last_touch(P)),
            format('  ~w 接到球。~n', [Q]), Result = delivered
        ;   assertz(ball(free(To))),
            retractall(last_touch(_)), assertz(last_touch(P)),
            format('  球落在 ~w。~n', [To]), Result = loose )
    ),
    bump(Result),
    (   Result == intercepted -> true ; add_score(P) ).

take_free(P) :-
    ball(free(C)), pos(P, C), !,
    retractall(ball(_)), assertz(ball(held(P))),
    format('  ~w 捡起地上的球。~n', [P]).
take_free(_).

% 猴捡到球：换身份
if_monkey_takes(P) :-
    ball(held(P)), role(P, monkey), !,
    retract(role(P, _)), assertz(role(P, human)),
    ( last_touch(L) -> true ; L = P ),
    retractall(role(L,_)), assertz(role(L, monkey)),
    retractall(last_touch(_)), assertz(last_touch(P)),
    format('  ~w 抢到球！~w 变猴。~n', [P, L]).
if_monkey_takes(_).

bump(K) :- ( retract(stat(K,N)) -> N1 is N+1 ; N1 = 1 ), assertz(stat(K,N1)).

add_score(P) :-
    retract(score(P, N)), !, N1 is N+1, assertz(score(P, N1)),
    ( win_score(Lim), N1 >= Lim -> format('  ~w 拿到 ~w 分，够了！~n', [P, N1])
    ; format('  ~w 得分（~w 分）。~n', [P, N1]) ).
bump(K) :- ( retract(stat(K,N)) -> N1 is N+1 ; N1 = 1 ), assertz(stat(K,N1)).

add_score(P) :- assertz(score(P, 1)).

% ------------------------------------------------------------------ 玩家
legal_player_move(To) :- pos(you, From), role(you, monkey), cell_adj8(From, To).
legal_player_move(To) :- pos(you, From), role(you, human), cell_adj4(From, To).

do_move(P, To) :-
    retract(pos(P, _)), assertz(pos(P, To)),
    ( role(P, monkey) -> true ; take_free(P) ).

cmd(move(R,C)) :-
    (   legal_player_move(R-C)
    ->  do_move(you, R-C), format('你移动到 ~w/~w。~n', [R,C])
    ;   format('那里去不了（猴可斜走，人只走横纵）。~n') ).

cmd(pass(R,C)) :-
    (   ball(held(you)), pos(you, From), legal_pass(From, R-C)
    ->  do_pass(From, R-C, Res),
        true
    ;   format('传不了：要么手上没球，要么不是 2 格内的落点。~n') ).

cmd(pickup) :-
    (   ball(free(_)), pos(you, C), ball(free(C))
    ->  take_free(you), if_monkey_takes(you)
    ;   format('脚下没有球。~n') ).

% ------------------------------------------------------------------ AI
% 持球者的选择交给 PDDL：目标格由 Prolog 按「离猴最远」挑，路径由 planner 求
ai_holds(P) :-
    pos(P, Here), role(P, human),
    findall(G, safe_goal(Here, G), Goals0), sort(Goals0, Goals),
    (   Goals = [] -> ai_move_away(P)
    ;   pick_goal(Here, Goals, Goal),
        plan_to(Here, Goal, Actions),
        (   Actions = [_|_] -> run_plan(P, Actions) ; ai_move_away(P) )
    ).

safe_goal(Here, G) :-
    legal_pass(Here, G),
    \+ (pos(M, G), role(M, monkey)),
    monkey_of(Mk), pos(Mk, MkPos), dist(G, MkPos, D), D >= 3.

pick_goal(_Here, Goals, Best) :-
    monkey_of(Mk), pos(Mk, Mp),
    findall(D-G, (member(G, Goals), dist(G, Mp, D)), Pairs),
    sort(0, @>=, Pairs, [_-Best|_]).

% 写 problem、调 planner、取计划
plan_to(Here, Goal, Actions) :-
    problem_file(File),
    write_problem(File, Here, Goal),
    (   planner_exe(Exe),
        pddl_path('monkey-domain.pddl', Dom),
        catch(run_pyperplan_soln(Exe, Dom, File, Actions),
              _, Actions = [])
    ->  true ; Actions = [] ).

atom_to_cell(A, R-C) :- atom_string(A, Str), split_string(Str, "_", "", ["c"|Parts]),
    Parts = [Rs, Cs], number_string(R, Rs), number_string(C, Cs).

run_plan(P, [First|_]) :-
    (   First = move(_, FA, TA), atom_to_cell(FA, F), atom_to_cell(TA, T),
        pos(P, F)
    ->  retract(pos(P, _)), assertz(pos(P, T)), take_free(P),
        format('  ~w 移动到 ~w（规划器给出）。~n', [P, T])
    ;   First = pass(_, FA, TA), atom_to_cell(FA, F), atom_to_cell(TA, T),
        ball(held(P)), pos(P, F)
    ->  do_pass(F, T, _)
    ;   format('  ~w 没有可执行的计划动作。~n', [P]) ).

ai_move_away(P) :-
    pos(P, Here), monkey_of(Mk), pos(Mk, MkPos),
    findall(D-T, (cell_adj4(Here, T), dist(T, MkPos, D)), Pairs),
    (   Pairs = [] -> true
    ;   sort(0, @>=, Pairs, [_-T0|_]),
        retract(pos(P, _)), assertz(pos(P, T0)), take_free(P),
        format('  ~w 移动到 ~w。~n', [P, T0]) ).

ai_chase(P) :-
    goal_cell(G), pos(P, Here), dist(Here, G, D0),
    findall(D1-T, (cell_adj8(Here, T), dist(T, G, D1), D1 < D0), Pairs),
    (   Pairs = [] -> true
    ;   sort(0, @=<, Pairs, [_-T0|_]),
        retract(pos(P, _)), assertz(pos(P, T0)),
        format('  ~w 追向 ~w。~n', [P, T0]),
        take_free(P), if_monkey_takes(P) ).

goal_cell(G) :- ( ball(held(P)) -> pos(P, G) ; ball(free(G)) ).

ai_turn(P) :-
    role(P, monkey), !, ai_chase(P).
ai_turn(P) :-
    ball(held(P)), !, ai_holds(P).
ai_turn(P) :-
    ai_move_away(P).

% ------------------------------------------------------------------ 主循环
turn_tick :- retract(turn(T)), T1 is T+1, assertz(turn(T1)).

finished(win)  :- score(you,S), win_score(W), S >= W, !.
finished(lose) :- win_score(W), ( score(h1,S), S >= W ; score(h2,S), S >= W ), !.
finished(lose) :- turn(T), max_turn(M), T > M.

play_turn(Cmd) :-
    cmd(Cmd),
    players(Ps), forall(member(P, Ps), (P \== you -> ai_turn(P) ; true)),
    turn_tick.

loop :-
    (   finished(win)  -> show, win_score(Lim), format('~n*** 你赢了：先到 ~w 分。~n', [Lim])
    ;   finished(lose) -> show, format('~n*** 回合用完，被耍了。~n')
    ;   show, format('~n命令: move(R,C) | pass(R,C) | pickup | quit.~n'),
        read(Cmd),
        (   Cmd == quit -> true
        ;   catch(play_turn(Cmd), E, (print_message(error, E), true)), loop )
    ).

instructions :-
    format('~n=== Monkey in the Middle ===~n'),
    format('三个角色完全对称：谁当猴谁不能得分，传球成功 +1，先到 8 分赢。~n'),
    format('move(R,C)   移动到相邻格（猴可斜走，人只走横纵）~n'),
    format('pass(R,C)   传球：球飞 2 格（横/纵/斜），落点可以是空格~n'),
    format('pickup      捡起脚下的球~n'),
    win_score(Lim), format('赢：你先拿到 ~w 分。输：对手先到 ~w 分，或超过 60 回合。~n~n', [Lim,Lim]).

start :- init, instructions, loop.

% ------------------------------------------------------------------ 测试入口
demo(Cmds) :- init, demo_(Cmds).

demo_([]) :- show, report.
demo_([C|Cs]) :- ( finished(_) -> show, report
                 ; format('~n> ~w~n', [C]),
                   catch(play_turn(C), E, (print_message(error,E), true)),
                   demo_(Cs) ).

report :- ( finished(win) -> format('结果：赢~n')
          ; finished(lose) -> format('结果：输（回合用尽）~n')
          ; format('结果：未结束~n') ).

% ------------------------------------------------------------------ PDDL 输出
planner_exe('C:/Users/21006/AppData/Local/Programs/Python/Python313/Scripts/pyperplan.exe').
problem_file(P) :- pddl_path('problem.pddl', P).

cell_atom(R-C, A) :- format(atom(A), 'c_~w_~w', [R, C]).

write_problem(File, Here, Goal) :-
    in_board(Here), in_board(Goal),
    findall(A, (board_cell(C), cell_atom(C, A)), Cells),
    cell_atom(Here, HA), cell_atom(Goal, GA),
    findall(m(HA1,TA1), (board_cell(C1), cell_atom(C1,HA1), cell_adj4(C1,C2), cell_atom(C2,TA1)), Moves),
    findall(p(PA1,PA2), (board_cell(C3), cell_atom(C3,PA1), legal_pass(C3,C4),
                         cell_atom(C4,PA2)), Passes),
    open(File, write, S),
    format(S, '(define (problem monkey-1)~n', []),
    format(S, '(:domain monkey)~n', []),
    format(S, '(:objects~n', []),
    forall(member(CA, Cells), format(S, '  ~w - cell~n', [CA])),
    format(S, '  h1 - agent~n)~n', []),
    format(S, '(:init~n', []),
    format(S, '  (at h1 ~w)~n', [HA]),
    format(S, '  (holds h1)~n', []),
    forall(member(m(Fm,Tm), Moves), format(S, '  (can-move ~w ~w)~n', [Fm, Tm])),
    forall(member(p(Pf,Pt), Passes), format(S, '  (can-pass ~w ~w)~n', [Pf, Pt])),
    format(S, ')~n', []),
    format(S, '(:goal (ball-at ~w))~n', [GA]),
    format(S, ')~n', []),
    close(S).

% ------------------------------------------------------------------ 自检
% 随机合法动作跑 N 回合，只关心「不报错、能结束」
selftest(N) :- init, selftest_(N).

selftest_(0) :- !, finish_line.
selftest_(N) :-
    (   finished(_) -> finish_line
    ;   random_cmd(C),
        ( catch(play_turn(C), E, (print_message(error, E), true)) -> true
        ; format('  [跳过 ~w]~n', [C]) ),
        N1 is N-1, selftest_(N1) ).

finish_line :- show, report.

random_cmd(C) :-
    random(0, 100, R),
    (   ball(free(_)), pos(you, P), ball(free(P)) -> C = pickup
    ;   ball(held(you)), pos(you, From), findall(T, pass_target(From, T), Ts), Ts \== [], R < 60
    ->  random_member(T, Ts), T = R2-C2, C = pass(R2, C2)
    ;   pos(you, P), role(you, R0), ( R0 == monkey -> Q = 8 ; Q = 4 ),
        ( Q == 8 -> findall(T, cell_adj8(P, T), Ns) ; findall(T, cell_adj4(P, T), Ns) ),
        random_member(T, Ns), T = R3-C3, C = move(R3, C3) ).

% ==================================================================
%  公平性模拟：三个角色都用同一套策略（不调规划器，只看规则本身）
%  ?- sim(20).
% ==================================================================
ball_pos(C) :- ball(free(C)), !.
ball_pos(C) :- ball(held(P)), pos(P, C).

monkey_pos(C) :- role(M, monkey), pos(M, C).

pol(P) :- role(P, monkey), !, chase_fast(P).
pol(P) :- ball(held(P)), !, holder_fast(P).
pol(P) :- support_fast(P).

chase_fast(P) :-
    ball_pos(T), pos(P, Here), best_step(Here, T, 8, To), move_raw(P, To),
    ( ball(free(To)) -> take_free(P), if_monkey_takes(P) ; true ).

holder_fast(P) :-
    pos(P, Here), monkey_pos(MP),
    findall(K-S-T, (legal_pass(Here, T), \+ (pos(M, T), role(M, monkey)),
                    ( pos(Q, T), role(Q, human) -> K = 1 ; K = 0 ),
                    dist(T, MP, S)), L0),
    L0 \== [], !, sort(0, @>=, L0, [_-_-T0|_]), do_pass(Here, T0, _).
holder_fast(P) :-
    pos(P, Here), monkey_pos(MP), best_step(Here, MP, 4, To), move_raw(P, To).

support_fast(P) :-
    ball_pos(B), pos(P, Here), Here \== B, !,
    (   best_step(Here, B, 4, To)
    ->  move_raw(P, To), take_free(P), if_monkey_takes(P)
    ;   true ).
support_fast(_).

best_step(From, Target, N, To) :-
    findall(D-T, (step_from(From, N, T), dist(T, Target, D)), L),
    sort(0, @=<, L, [_-To|_]).

step_from(P, 8, T) :- cell_adj8(P, T).
step_from(P, 4, T) :- cell_adj4(P, T).

move_raw(P, To) :- retract(pos(P, _)), assertz(pos(P, To)).

init_sim(Start) :-
    retractall(stat(_,_)),
    retractall(role(_,_)), retractall(score(_,_)), retractall(turn(_)),
    retractall(ball(_)), retractall(last_touch(_)),
    % 三个座位随机分配给 A/B/C，避免"坐哪个位置"混进胜率
    random_permutation([2-4, 6-4, 4-2], [S1,S2,S3]),
    assertz(pos(you, S1)), assertz(pos(h1, S2)), assertz(pos(h2, S3)),
    assertz(score(you,0)), assertz(score(h1,0)), assertz(score(h2,0)),
    assertz(turn(1)),
    random_permutation([you,h1,h2], Order),
    select(Start, Order, Others),
    forall(member(O, Others), assertz(role(O, human))),
    assertz(role(Start, monkey)),
    % 开局：球在某人手上，持球者与猴都随机，且不绑定
    Others = [H|_],
    assertz(ball(held(H))), assertz(last_touch(H)).

winner(W) :- win_score(Lim), score(P, N), N >= Lim, !, W = P.

play_all([]).
play_all([P|Ps]) :-
    (   pol(P) -> true ; format('  [~w 无法行动]~n', [P]) ),
    play_all(Ps).

sim(N) :- format('局  初始猴  胜者  回合~n'), forall(between(1,N,I), one_sim(I)).

one_game(Start, W, T) :-
    random_between(1, 3, K),
    ( K =:= 1 -> Start = you ; K =:= 2 -> Start = h1 ; Start = h2 ),
    init_sim(Start), loop_sim(W, T).

one_sim(I) :-
    one_game(Start, W, T),
    ( stat(delivered,D)->true;D=0 ), ( stat(loose,Ls)->true;Ls=0 ), ( stat(intercepted,I0)->true;I0=0 ),
    format('~w   ~w     ~w    ~w   传球~w(到人~w 落地~w 被截~w)~n', [I, Start, W, T, D+Ls+I0, D, Ls, I0]).

loop_sim(W, T) :-
    (   winner(W0) -> W = W0, turn(T)
    ;   turn(T0), max_turn(M), T0 > M -> W = none, T = T0
    ;   random_permutation([you,h1,h2], Order), play_all(Order),
        retract(turn(T0)), T1 is T0+1, assertz(turn(T1)),
        loop_sim(W, T) ).


% 汇总：每个初始猴 × 每个胜者的局数
count(X, L, N) :- findall(x, member(X, L), Xs), length(Xs, N).

simstat(N) :-
    findall(S-W-T, (between(1,N,_), one_game(S,W,T)), L),
    format('~n局数 ~w~n初始猴\\胜者   you   h1   h2  none   平均回合~n', [N]),
    forall(member(S0, [you,h1,h2]),
        ( findall(W, member(S0-W-_, L), Ws),
          findall(T, member(S0-_-T, L), Ts),
          sum_list(Ts, Sum), length(Ts, Cnt), Avg is Sum/Cnt,
          count(you,Ws,C1), count(h1,Ws,C2), count(h2,Ws,C3), count(none,Ws,C4),
          format('| ~w          ~w    ~w    ~w    ~w      ~1f~n', [S0,C1,C2,C3,C4,Avg]) )),
    findall(W, member(_-W-_, L), AllW),
    count(you,AllW,A1), count(h1,AllW,A2), count(h2,AllW,A3), count(none,AllW,A4),
    format('| 合计        ~w    ~w    ~w    ~w~n', [A1,A2,A3,A4]).


% ---- 固定回合数的公平性测试：跑满 T 回合，比终局得分 ----
run_turns(0) :- !.
run_turns(K) :-
    random_permutation([you,h1,h2], Order),
    play_all(Order),
    retract(turn(T0)), T1 is T0+1, assertz(turn(T1)),
    K1 is K-1, run_turns(K1).

top_score(Mx) :-
    findall(P-S, score(P,S), L),
    sort(2, @>=, L, [Mx-S1, _-S2|_]),
    ( S1 =:= S2 -> Mx = tie ; true ).
top_score(Mx) :-
    findall(P-S, score(P,S), L), L = [_], L = [Mx-_].

simfixed(N, Turns) :-
    findall(S-Mx, (between(1,N,_), one_fixed(S,Mx,Turns)), L),
    format('~n局数 ~w，每局固定 ~w 回合（每人 ~w 次行动）~n', [N, Turns, Turns//3]),
    format('初始猴\\终局最高   you   h1   h2   tie~n'),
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
    format('| 合计          ~w    ~w    ~w    ~w~n', [T1,T2,T3,T4]).

one_fixed(Start, Mx, Turns) :-
    random_between(1, 3, K),
    ( K =:= 1 -> Start = you ; K =:= 2 -> Start = h1 ; Start = h2 ),
    init_sim(Start),
    run_turns(Turns),
    top_score(Mx).
