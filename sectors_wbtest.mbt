///|
test "sector chains are ordered by links, including noncontiguous blocks" {
  let ids = chain(2, [1, -2, 0], 3, Some(3))
  assert_eq(ids, [2, 0, 1])
  assert_eq(chain(-2, [], 0, Some(0)), [])
}

///|
test "chain length must agree with declared length" {
  for n in [1, 3] {
    let rejected = try {
      ignore(chain(0, [1, -2], 2, Some(n)))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "cycles, free markers and out-of-file indices produce typed errors" {
  for table in [[0], [-1], [9]] {
    let rejected = try {
      ignore(chain(0, table, 1, None))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "Unicode rejects invalid length and unpaired surrogates" {
  for data in [b"\x01", b"\x00\xd8"] {
    let rejected = try {
      ignore(wide(data, 0, data.length()))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}
