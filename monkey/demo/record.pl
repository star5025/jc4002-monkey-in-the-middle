/* Record three automatic games into frames.js for replay.html */
:- consult('../game.pl').

row_str(R, S) :-
    size(N), findall(Ch, (between(1,N,C), marker_at(R,C,Ch)), L),
    atomic_list_concat(L, '', S).

roles_str(RS) :-
    findall(PR, (member(P,[you,h1,h2]), role(P,PR)), L),
    atomic_list_concat(L, '/', RS).

snap(S) :-
    turn(T), term_string(T, TS),
    findall(Q, (between(1,7,R), row_str(R,Rs),
                atomic_list_concat(['"', Rs, '"'], Q)), RowsQ),
    atomic_list_concat(RowsQ, ',', BJ),
    score(you,A), score(h1,B), score(h2,C),
    term_string(A,AS), term_string(B,BS), term_string(C,CS),
    roles_str(RS),
    ( winner(W0) -> term_string(W0, W) ; W = '' ),
    holder_fields(HJ),
    atomic_list_concat(['{"t":',TS,',"b":[',BJ,'],"s":[',AS,',',BS,',',CS,
                        '],"r":"',RS,'","w":"',W,'",',HJ,'}'], S).

holder_fields(J) :-
    (   ball(held(H)), pos(H, R-C)
    ->  I is (R-1)*7 + (C-1), term_string(H, HS),
        term_string(I, IS),
        atomic_list_concat(['"h":"',HS,'","i":',IS], J)
    ;   J = '"h":"","i":-1' ).

play_until(Acc, Frames) :-
    snap(S0),
    (   winner(_) -> Frames = [S0|Acc]
    ;   turn(T), max_turn(M), T > M -> Frames = [S0|Acc]
    ;   maybe_spawn,
        random_permutation([you,h1,h2], Order), play_all(Order),
        retract(turn(T0)), T1 is T0+1, assertz(turn(T1)),
        play_until([S0|Acc], Frames) ).

play_game(Frames) :- init, play_until([], Rev), reverse(Rev, Frames).

main :-
    open('frames.js', write, S),
    format(S, 'window.GAMES = [~n', []),
    forall((between(1,3,G), play_game(Fr)),
           ( format(S, '  {id:~w, frames:[~n', [G]),
             forall(member(F, Fr), format(S, '    ~w,~n', [F])),
             format(S, '  ]},~n', []) )),
    format(S, '];~n', []),
    close(S),
    writeln('frames.js written').
