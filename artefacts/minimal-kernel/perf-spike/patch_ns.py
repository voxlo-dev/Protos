"""Spike: namespaces as short association lists instead of hash tables (throwaway)."""
from pathlib import Path

S = Path(__file__).resolve().parent / "spike" / "lib"


def patch(name, pairs):
    p = S / name
    with open(p, "r", encoding="utf-8", newline="") as f:
        text = f.read()
    for old, new in pairs:
        assert text.count(old) == 1, (name, old, text.count(old))
        text = text.replace(old, new)
    with open(p, "w", encoding="utf-8", newline="") as f:
        f.write(text)


patch("types.ml", [
    (r"and ns = { kind : nskind; tbl : (string, value) Hashtbl.t }",
     r"and ns = { kind : nskind; mutable items : (string * value) list }"),
])

patch("frame.ml", [
    (r"let r = List.find_opt (fun n -> incr c_probe; Hashtbl.mem n.tbl k) e in",
     r"let r = List.find_opt (fun n -> incr c_probe; List.exists (fun (k', _) -> String.equal k' k) n.items) e in"),
])

patch("eval.ml", [
    (r"let lookup k =" "\n" r"  match Frame.find_ns k with Some n -> Hashtbl.find_opt n.tbl k | None -> Hashtbl.find_opt mem k",
     r"let ns_put (n : ns) k v = n.items <- (k, v) :: List.filter (fun (k', _) -> not (String.equal k' k)) n.items" "\n"
     r"let ns_del (n : ns) k = n.items <- List.filter (fun (k', _) -> not (String.equal k' k)) n.items" "\n"
     r"let lookup k =" "\n"
     r"  match Frame.find_ns k with" "\n"
     r"  | Some n -> List.find_map (fun (k', v) -> if String.equal k' k then Some v else None) n.items" "\n"
     r"  | None -> Hashtbl.find_opt mem k"),
    (r"Some n -> Hashtbl.replace n.tbl k v | None -> Build.set_mem k v",
     r"Some n -> ns_put n k v | None -> Build.set_mem k v"),
    (r"Some n -> Hashtbl.remove n.tbl k | None -> Build.del_mem k",
     r"Some n -> ns_del n k | None -> Build.del_mem k"),
    (r"   | Some n -> Hashtbl.replace n.tbl k v" "\n" r"   | None -> Build.set_mem k v);",
     r"   | Some n -> ns_put n k v" "\n" r"   | None -> Build.set_mem k v);"),
    (r"let act = { kind = Act; tbl = Hashtbl.create 8 } in",
     r"let act = { kind = Act; items = [] } in"),
    (r"List.iter (fun (dst, v) -> Hashtbl.replace act.tbl dst v) scalars;",
     r"List.iter (fun (dst, v) -> ns_put act dst v) scalars;"),
    (r"Hashtbl.replace act.tbl dst (seq_of_list typ vs))",
     r"ns_put act dst (seq_of_list typ vs))"),
    (r"{ kind = Scope; tbl = Hashtbl.create 8 } :: base",
     r"{ kind = Scope; items = [] } :: base"),
])
print("patched")
