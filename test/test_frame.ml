(* Suite "frame". *)

open Protos
open Types
open Helpers

(* --- frame: stack, depth limit ---------------------------------------------- *)

let mk_frame ?(dline = 0) ?(env = []) fid : frame =
  { fid; body = { units = [||] }; dline; src = ""; env; result = Nil }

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
  Frame.push { fid = 0; body = { units = [||] }; dline = 0; src = "x.prs"; env = []; result = Nil };
  Alcotest.(check string) "top-level (src)" " in top-level (x.prs)" (Frame.context ());
  Frame.reset ();
  Frame.push (mk_frame 0);
  Alcotest.(check string) "no src ⇒ unchanged" " in top-level" (Frame.context ())

(* --- environment: env, find_ns, innermost_scope (ADR 0101) ------------------ *)

let mk_ns kind kvs =
  let tbl = Hashtbl.create 4 in
  List.iter (fun (k, v) -> Hashtbl.replace tbl k v) kvs;
  { kind; tbl }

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

let suite =
  [ Alcotest.test_case "push/pop" `Quick t_push_pop
  ; Alcotest.test_case "depth limit" `Quick t_depth_limit
  ; Alcotest.test_case "context names frame 0's source" `Quick t_context_names_src
  ; Alcotest.test_case "env is the top frame's" `Quick t_env_is_the_top_frames
  ; Alcotest.test_case "find_ns resolves innermost-out" `Quick t_find_ns_innermost_first
  ; Alcotest.test_case "innermost_scope skips Act namespaces" `Quick t_innermost_scope_skips_act
  ]
