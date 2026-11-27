(* Suite "frame". *)

open Protos
open Types
open Helpers

(* --- frame: stack, depth limit ---------------------------------------------- *)

let mk_frame ?(dline = 0) ?(env = []) fid : frame =
  { fid; body = { btoks = [||]; pos = 0; gram = Live; owner = None }; dline; fsrc = ""; uline = 0; env; result = Nil }

let t_push_pop () =
  Frame.reset ();
  Frame.push (mk_frame 0);
  Frame.push (mk_frame 5);
  Alcotest.(check (list int)) "chain is innermost-first" [ 5; 0 ] (Frame.chain ());
  Alcotest.(check int) "depth 2" 2 !Frame.depth;
  Alcotest.(check string) "context names each frame, top-level last"
    " in macro#5 <- top-level" (Frame.context ());
  Frame.pop ();
  Alcotest.(check (list int)) "back to frame 0" [ 0 ] (Frame.chain ())

let t_depth_limit () =
  Frame.reset ();
  Frame.max_depth := 3;
  Frame.push (mk_frame 0);
  Frame.push (mk_frame 1);
  Frame.push (mk_frame 2);
  Fun.protect ~finally:(fun () -> Frame.max_depth := 10000) (fun () ->
      expect_run (fun () -> Frame.push (mk_frame 3)))

(* ADR 0054: frame 0 names the stream it drives, so nested top-levels (P5) don't collapse into
   indistinguishable "top-level" links. Only frame 0 carries it — a macro frame's tokens speak
   for its origin instead (see [frame.src]'s comment in types.ml). *)

let t_context_names_src () =
  Frame.reset ();
  Frame.push { fid = 0; body = { btoks = [||]; pos = 0; gram = Live; owner = None }; dline = 0; fsrc = "x.prs"; uline = 0; env = []; result = Nil };
  Alcotest.(check string) "top-level (src)" " in top-level (x.prs)" (Frame.context ());
  Frame.reset ();
  Frame.push (mk_frame 0);
  Alcotest.(check string) "no src ⇒ unchanged" " in top-level" (Frame.context ())

(* --- environment: env, find_ns, innermost_scope (ADR 0101) ------------------ *)

let mk_ns kind kvs =
  let n = Frame.ns_make kind in
  List.iter (fun (k, v) -> Frame.ns_set n k v) kvs;
  n

let t_env_is_the_top_frames () =
  Frame.reset ();
  Alcotest.(check int) "no frame ⇒ empty env" 0 (List.length (Frame.env ()));
  let act = mk_ns Act [ ("A", Val (Int 1)) ] in
  Frame.push (mk_frame 0);
  Frame.push (mk_frame ~env:[ act ] 5);
  Alcotest.(check bool) "the top frame's env" true
    (match Frame.env () with [ n ] -> n == act | _ -> false);
  Frame.pop ();
  Alcotest.(check int) "frame 0 has []" 0 (List.length (Frame.env ()))

let t_find_ns_innermost_first () =
  Frame.reset ();
  let sc = mk_ns Scope [ ("A", Val (Int 1)) ] in
  let act = mk_ns Act [ ("A", Val (Int 2)); ("B", Val (Int 3)) ] in
  Frame.push (mk_frame ~env:[ sc; act ] 1);
  let is n = function Some m -> m == n | None -> false in
  Alcotest.(check bool) "a key held twice resolves to the innermost" true (is sc (Frame.find_ns "A"));
  Alcotest.(check bool) "an outer-only key resolves outward" true (is act (Frame.find_ns "B"));
  Alcotest.(check bool) "a key in no namespace" true (Frame.find_ns "C" = None)

let t_innermost_scope_skips_act () =
  Frame.reset ();
  let s1 = mk_ns Scope [] and s2 = mk_ns Scope [] and act = mk_ns Act [] in
  Frame.push (mk_frame ~env:[ act; s1; s2 ] 1);
  Alcotest.(check bool) "first Scope from the inside" true
    (match Frame.innermost_scope () with Some n -> n == s1 | None -> false);
  Frame.reset ();
  Frame.push (mk_frame ~env:[ act ] 1);
  Alcotest.(check bool) "only Act namespaces ⇒ none" true (Frame.innermost_scope () = None)

(* --- propagation of grammar changes (ADR 0112) ---------------------------------- *)

let own_frame ?(g = Grammar.empty) fid : frame =
  { (mk_frame fid) with
    body = { btoks = [||]; pos = 0; gram = Own { g; added = []; removed = [] }; owner = None } }

let live_frame fid : frame = mk_frame fid

(* the observable state of an [Own] frame: its grammar and its delta *)
let own_state (f : frame) =
  match f.body.gram with
  | Own o -> (o.g, o.added, o.removed)
  | Live -> Alcotest.fail "expected an Own frame"

let stamped rv = { (mk ~prec:50 ~right:false ~role:Nud ~head:"zz" ~pattern:[ PTerm "zz" ]) with rv }

let t_propagate_own_frames () =
  Frame.reset ();
  let a = own_frame 1 and b = own_frame 2 in
  Frame.push a;
  Frame.push b;
  Frame.propagate (GAdd (stamped 5)) ~v:5;
  List.iter
    (fun f ->
      let g, added, removed = own_state f in
      Alcotest.(check int) "grammar v is the given v" 5 g.v;
      Alcotest.(check (list int)) "the rule is in, with its own rv" [ 5 ]
        (List.map (fun (r : rule) -> r.rv) (Grammar.find_nud g "zz"));
      Alcotest.(check (list int)) "delta: added" [ 5 ] added;
      Alcotest.(check (list int)) "delta: removed" [] removed)
    [ a; b ]

let t_propagate_skips_live () =
  Frame.reset ();
  let top = live_frame 0 and m = own_frame 1 in
  Frame.push top;
  Frame.push m;
  Frame.propagate (GAdd (stamped 5)) ~v:5;
  Alcotest.(check bool) "frame 0 keeps reading Grammar.current" true
    (match top.body.gram with Live -> true | Own _ -> false);
  let _, added, _ = own_state m in
  Alcotest.(check (list int)) "the Own frame above it is updated" [ 5 ] added

let t_propagate_remove_of_foreign_rule () =
  Frame.reset ();
  let m = own_frame 1 in
  Frame.push m;
  Frame.propagate (GRemove (stamped 9)) ~v:9;
  let g, added, removed = own_state m in
  Alcotest.(check int) "grammar untouched" 0 g.v;
  Alcotest.(check (list int)) "no delta: added" [] added;
  Alcotest.(check (list int)) "no delta: removed" [] removed

let t_propagate_remove_of_cap_rule () =
  Frame.reset ();
  let cap = Grammar.install Grammar.empty (mk ~prec:50 ~right:false ~role:Nud ~head:"zz" ~pattern:[ PTerm "zz" ]) in
  let m = own_frame ~g:cap 1 in
  Frame.push m;
  let r = List.hd (Grammar.find_nud cap "zz") in
  Frame.propagate (GRemove r) ~v:2;
  let g, added, removed = own_state m in
  Alcotest.(check int) "grammar v is the given v" 2 g.v;
  Alcotest.(check int) "the rule is gone" 0 (List.length (Grammar.find_nud g "zz"));
  Alcotest.(check (list int)) "delta: added" [] added;
  Alcotest.(check (list int)) "delta: the cap rule's rv is removed" [ r.rv ] removed

let t_propagate_add_then_remove_nets_empty () =
  Frame.reset ();
  let m = own_frame 1 in
  Frame.push m;
  let r = stamped 5 in
  Frame.propagate (GAdd r) ~v:5;
  Frame.propagate (GRemove r) ~v:6;
  let g, added, removed = own_state m in
  Alcotest.(check int) "grammar v follows the last change" 6 g.v;
  Alcotest.(check int) "the rule is gone" 0 (List.length (Grammar.find_nud g "zz"));
  Alcotest.(check (list int)) "delta: added" [] added;
  Alcotest.(check (list int)) "delta: removed" [] removed

let suite =
  [ Alcotest.test_case "push/pop" `Quick t_push_pop
  ; Alcotest.test_case "depth limit" `Quick t_depth_limit
  ; Alcotest.test_case "context names frame 0's source" `Quick t_context_names_src
  ; Alcotest.test_case "env is the top frame's" `Quick t_env_is_the_top_frames
  ; Alcotest.test_case "find_ns resolves innermost-out" `Quick t_find_ns_innermost_first
  ; Alcotest.test_case "innermost_scope skips Act namespaces" `Quick t_innermost_scope_skips_act
  ; Alcotest.test_case "propagate updates every Own frame" `Quick t_propagate_own_frames
  ; Alcotest.test_case "propagate skips a Live frame" `Quick t_propagate_skips_live
  ; Alcotest.test_case "propagate: removing a rule the frame lacks is a no-op" `Quick
      t_propagate_remove_of_foreign_rule
  ; Alcotest.test_case "propagate: removing a cap rule records it in the delta" `Quick
      t_propagate_remove_of_cap_rule
  ; Alcotest.test_case "propagate: add then remove nets an empty delta" `Quick
      t_propagate_add_then_remove_nets_empty
  ]
