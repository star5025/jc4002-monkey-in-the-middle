/* ===================================================================
   Monkey in the Middle - web UI backend
   ---------------------------------------------------------------
   Usage:
       ?- [web].
       ?- start_web.        % opens http://127.0.0.1:8777/
       ?- stop_web.         % shuts it down

   Design:
     - This file is only a shell; no game rule lives here. The one hook in
       game.pl is step_hook/1: an optional, silent observer used to snapshot
       the state after each character acts (you -> h1 -> h2), so the browser
       can redraw one character at a time.
     - One request equals one play_turn/1, exactly the step the terminal loop takes.
     - Output is captured with with_output_to and returned as text, so the console stays quiet.
   =================================================================== */

:- consult('game.pl').
:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).

:- dynamic web_running/0.
:- dynamic recording/0.
:- dynamic web_base/1.
:- dynamic game_seed/1.

:- prolog_load_context(directory, D), assertz(web_base(D)).

% ------------------------------------------------------------------ routing
:- http_handler(root(.),            serve_index,  []).
:- http_handler(root(demo),         serve_demo,   []).
:- http_handler(root(api/state),    api_state,    []).
:- http_handler(root(api/cmd),      api_cmd,      [methods([post])]).
:- http_handler(root(api/new),      api_new,      [methods([post])]).
:- http_handler(root(api/help),     api_help,     []).

serve_index(_Request) :-
    web_dir(Dir),
    atomic_list_concat([Dir, '/index.html'], File),
    setup_call_cleanup(open(File, read, S, [encoding(utf8)]),
                       read_string(S, _, Html),
                       close(S)),
    % no-store: an edited index.html must never come back from the browser cache,
    % otherwise a stale copy keeps running old scripts (seen with the demo buttons)
    format('Content-Type: text/html; charset=utf-8~nCache-Control: no-store~n~n~s', [Html]).

% Demo page: candidate UI layout (header, light theme, side-by-side output, guided tour, interactive pad).
% Kept as a separate file so the graded index.html is untouched until the demo is accepted.
serve_demo(_Request) :-
    web_dir(Dir),
    atomic_list_concat([Dir, '/demo.html'], File),
    setup_call_cleanup(open(File, read, S, [encoding(utf8)]),
                       read_string(S, _, Html),
                       close(S)),
    format('Content-Type: text/html; charset=utf-8~nCache-Control: no-store~n~n~s', [Html]).

web_dir(Dir) :-
    web_base(Base),
    atomic_list_concat([Base, '/webui'], Dir).

% Start a game if none exists, so refreshing the page cannot fail with a 500
ensure_init :- ( turn(_) -> true ; init ).

% ------------------------------------------------------------------ state serialisation
state_json(State) :- state_json(active, State).

% Mode passive: used for the mid-turn snapshots. It reads the status from what
% has already been decided instead of calling finished/1, because finished/1
% runs check_end/0 and that would freeze end_winner/1 before the remaining AI
% players have acted (h2 could still outscore h1 in the same turn).
state_json(Mode, _{ turn: T, max_turn: M, target: W,
              board: Board, scores: Scores, roles: Roles,
              holder: Holder, inv: Inv, ground: Ground,
              status: Status, ball_at: BallAt, pos: Pos }) :-
    turn(T), max_turn(M), win_score(W),
    size(N),
    findall(Row, (between(1, N, R), row_codes(R, Row)), Board),
    Scores = _{ you: SY, h1: S1, h2: S2 },
    score(you, SY), score(h1, S1), score(h2, S2),
    role(you, RY), role(h1, R1), role(h2, R2),
    Roles = _{ you: RY, h1: R1, h2: R2 },
    (   ball(held(H)) -> Holder = H ; Holder = '' ),
    (   ball(free(BC)) -> term_string(BC, BallAt) ; BallAt = '' ),
    pos(you, CY), term_string(CY, YS),
    pos(h1, C1), term_string(C1, AS),
    pos(h2, C2), term_string(C2, BS),
    Pos = pos{ you: YS, h1: AS, h2: BS },
    (   inventory(you, Inv0) -> inv_strings(Inv0, Inv) ; Inv = [] ),
    findall(S, (ground(C, I), term_string(C, CS), format(string(S), '~w@~w', [I, CS])), Ground),
    (   Mode == passive
    ->  (   end_winner(you) -> Status = win
        ;   end_winner(_)   -> Status = lose
        ;   T > M           -> Status = lose
        ;   Status = playing )
    ;   (   finished(win)  -> Status = win
        ;   finished(lose) -> Status = lose
        ;   Status = playing ) ).

% ---------------------------------------------------- per-character snapshots
% game.pl calls step_hook(Label) after the player and after each AI player has
% acted. While a command runs, this hook records the intermediate states so the
% browser can redraw one character at a time (you -> h1 -> h2 -> final state).
:- dynamic step_snaps/1, capturing/0.       % newest first; capture switch

capture_step(_Label) :-
    (   capturing
    ->  state_json(passive, S),
        retract(step_snaps(L)),
        assertz(step_snaps([S|L]))
    ;   true ).

start_capture :-
    retractall(step_snaps(_)),
    assertz(step_snaps([])),
    retractall(step_hook(_)),
    assertz((step_hook(Label) :- capture_step(Label))),
    assertz(capturing).

stop_capture(Steps) :-
    retractall(capturing),
    retractall(step_hook(_)),
    (   step_snaps(L) -> reverse(L, Steps) ; Steps = [] ),
    retractall(step_snaps(_)).

row_codes(R, Row) :-
    size(N),
    findall(Ch, (between(1, N, C), cell_code(R, C, Ch)), L),
    atomic_list_concat(L, Row).

% Priority: you > AI monkey > AI human > ball > item > empty
cell_code(R, C, '@') :- pos(you, R-C), !.
cell_code(R, C, 'M') :- pos(P, R-C), role(P, monkey), !.
cell_code(R, C, 'h') :- pos(_, R-C), !.
cell_code(R, C, 'o') :- ball(free(R-C)), !.
cell_code(R, C, 'g') :- ground(R-C, _), !.
cell_code(_, _, '.').

inv_strings([], []).
inv_strings([I-L|T], [S|R]) :-
    format(string(S), '~w(~w)', [I, L]),
    inv_strings(T, R).

% ------------------------------------------------------------------ API
api_state(_Request) :-
    ensure_init,
    state_json(State),
    reply_json_dict(State).

/* SWI keeps one random state per thread, and the HTTP server hands each request
   to whichever worker is free. Seeding only in api_new therefore made the game
   depend on thread scheduling: the same seed and the same commands produced
   different item spawns. Re-seeding from (seed, turn) at the start of every
   command makes a game reproducible again. */
seed_from_turn :-
    (   game_seed(S) -> true ; S = 0 ),
    (   turn(T) -> true ; T = 0 ),
    N is (S * 1000 + T) mod 2147483647,
    set_random(seed(N)).

/* Start a game. Optional body fields:
     seed: N        -> reproducible shuffle (same seed + same commands = same game)
     record: true   -> also write transcript.txt (commands + responses) */
api_new(Request) :-
    (   catch(http_read_json_dict(Request, Body), _, fail)
    ->  true
    ;   Body = _{} ),
    retractall(game_seed(_)),
    (   get_dict(seed, Body, Seed), integer(Seed)
    ->  assertz(game_seed(Seed)), Start = Seed
    ;   Start = 0 ),
    % turn/1 may still hold the previous game's counter, so seed the opening
    % shuffle explicitly instead of going through seed_from_turn.
    Opening is (Start * 1000) mod 2147483647,
    set_random(seed(Opening)),
    retractall(recording),
    (   get_dict(record, Body, true)
    ->  assertz(recording)
    ;   true ),
    catch(with_output_to(string(Log), init), _, Log = 'initialisation failed'),
    (   recording -> start_transcript ; true ),
    state_json(State),
    reply_json_dict(_{ log: Log, state: State }).

% ---------------------------------------------------------------- transcript
transcript_path(Path) :-
    web_dir(Dir), atomic_list_concat([Dir, '/../transcript.txt'], Path).

start_transcript :-
    catch(( transcript_path(P),
            open_wait(P, write, S),
            with_output_to(string(Header), instructions),
            format(S, '~w~n', [Header]),
            close(S) ), _, true ).

note_transcript(CmdText, Log) :-
    (   recording
    ->  catch(( transcript_path(P),
                open_wait(P, append, S),
                format(S, '> ~w~n~w~n', [CmdText, Log]),
                close(S) ), _, true )
    ;   true ).

api_help(_Request) :-
    catch(with_output_to(string(Log), instructions), _, Log = ''),
    reply_json_dict(_{ log: Log }).

api_cmd(Request) :-
    (   catch(http_read_json_dict(Request, Body), _, fail)
    ->  true
    ;   Body = _{ cmd: "" } ),
    (   get_dict(cmd, Body, CmdText), CmdText \== ""
    ->  seed_from_turn,
        setup_call_cleanup(start_capture,
                           run_command(CmdText, Log),
                           stop_capture(Steps)),
        note_transcript(CmdText, Log)
    ;   Log = 'no command received.', Steps = [] ),
    state_json(State),
    reply_json_dict(_{ log: Log, state: State, steps: Steps }).

% text -> term -> one turn
run_command(Text0, Log) :-
    normalize_space(string(Text1), Text0),
    (   sub_string(Text1, _, _, _, ".")
    ->  Text = Text1
    ;   string_concat(Text1, ".", Text) ),
    (   catch(read_term_from_atom(Text, Cmd, []), _, fail)
    ->  (   ground(Cmd)
        ->  do_turn(Cmd, Log)
        ;   format(string(Log), 'unbound variables in the command (e.g. move(R,C)): ~w', [Cmd]) )
    ;   format(string(Log), 'Unknown command: ~w', [Text0]) ).

do_turn(quit, 'Game ended (quit).') :- !.
do_turn(Cmd, Log) :-
    (   finished(_)
    ->  format(string(Log), 'This game is over - press "New game" to play again.', [])
    ;   catch(with_output_to(string(L0), play_turn(Cmd)), E,
              format(string(L0), 'internal error: ~w', [E]))
    ->  Log = L0
    ;   format(string(Log), 'That command did nothing (bad syntax or illegal in this position): ~w', [Cmd]) ).

% ------------------------------------------------------------------ local requests only
%   The http_server ip/1 option has no effect here (it still binds 0.0.0.0),
%   so the peer address is checked before dispatch and anything non-local gets 403.
guarded_dispatch(Request) :-
    (   memberchk(peer(ip(127,_,_,_)), Request)
    ->  http_dispatch(Request)
    ;   format('Status: 403 Forbidden~nContent-Type: text/plain; charset=utf-8~n~n', []),
        format('Only local connections are accepted.~n', [])
    ).

% ------------------------------------------------------------------ start / stop
start_web :- start_web(8777).

% Start on another port when 8777 is already taken.
start_web(Port) :-
    (   web_running
    ->  format('Web UI already running (port ~w).~n', [Port])
    ;   catch(http_server(guarded_dispatch, [port(Port)]), E,
              ( print_message(warning, E), fail )),
        assertz(web_running),
        format('~nWeb UI started -> http://127.0.0.1:~w/~n', [Port]),
        format('(stop with: stop_web.)~n~n', []) ).

stop_web :-
    (   web_running
    ->  catch(http_stop_server(8777, []), _, true),
        retractall(web_running),
        format('Web UI stopped.~n', [])
    ;   format('Web UI is not running.~n', []) ).
