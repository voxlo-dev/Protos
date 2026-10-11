(* Suite "frame". *)

open Protos
open Types
open Helpers

(* --- frame: stack, depth limit ---------------------------------------------- *)

let mk_frame ?(dline = 0) fid : frame =
  { fid; body = { units = [||] }; dline; src = ""; result = Nil }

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
  Frame.push { fid = 0; body = { units = [||] }; dline = 0; src = "x.prs"; result = Nil };
  Alcotest.(check string) "top-level (src)" " in top-level (x.prs)" (Frame.context ());
  Frame.reset ();
  Frame.push (mk_frame 0);
  Alcotest.(check string) "no src ⇒ unchanged" " in top-level" (Frame.context ())

let suite =
  [ Alcotest.test_case "push/pop" `Quick t_push_pop
  ; Alcotest.test_case "depth limit" `Quick t_depth_limit
  ; Alcotest.test_case "context names frame 0's source" `Quick t_context_names_src
  ]
