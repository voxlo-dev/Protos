let () =
  Alcotest.run "protos"
    [ ("lex", Test_lex.suite)
    ; ("grammar", Test_grammar.suite)
    ; ("parse", Test_parse.suite)
    ; ("build", Test_build.suite)
    ; ("groups", Test_groups.suite)
    ; ("frame", Test_frame.suite)
    ; ("eval", Test_eval.suite)
    ; ("quote", Test_quote.suite)
    ; ("oracle", Test_oracle.suite)
    ]
