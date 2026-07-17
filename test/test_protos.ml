let () =
  Alcotest.run "protos"
    [ ("placeholder", [ Alcotest.test_case "true" `Quick (fun () -> Alcotest.(check bool) "true" true true) ]) ]
