/* Fairness driver for Monkey in the Middle.
 *
 * Plays N games with the shared pol/1 policy (all three seats use the same
 * policy, no planner is called) and writes one TSV row per game:
 *
 *   game  start_monkey  winner  turns  score_you  score_h1  score_h2
 *   human_pts  monkey_pts  delivered  loose  intercepted
 *
 * The random seed is fixed, so the whole run is reproducible.
 * Run from the project root:
 *   swipl -q -s fairness/fairness_1000.pl \
 *         -g "run_fairness(1000, 20261224, 'fairness/results_1000.tsv'), halt."
 */

:- prolog_load_context(directory, Dir),
   atomic_list_concat([Dir, '/../monkey/game.pl'], GameFile),
   consult(GameFile).

stat_or(K, D, V) :- ( stat(K, V) -> true ; V = D ).

run_fairness(N, Seed, File) :-
    set_random(seed(Seed)),
    open(File, write, S),
    format(S, 'game\tstart_monkey\twinner\tturns\tscore_you\tscore_h1\tscore_h2\thuman_pts\tmonkey_pts\tdelivered\tloose\tintercepted~n', []),
    forall(between(1, N, I),
           ( one_game(Start, W, T),
             score(you, SY), score(h1, S1), score(h2, S2),
             stat_or(score_human, 0, HP), stat_or(score_monkey, 0, MP),
             stat_or(delivered, 0, D), stat_or(loose, 0, Ls),
             stat_or(intercepted, 0, I0),
             format(S, '~w\t~w\t~w\t~w\t~w\t~w\t~w\t~w\t~w\t~w\t~w\t~w~n',
                    [I, Start, W, T, SY, S1, S2, HP, MP, D, Ls, I0]) )),
    close(S),
    format('wrote ~w games to ~w (seed ~w)~n', [N, File, Seed]).
