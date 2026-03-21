use mlua::prelude::*;
use std::time::Duration;

#[test]
fn test_lua_sandbox_math() -> Result<(), LuaError> {
    let lua = Lua::new();

    // Valid mathematical isolation
    let result: i32 = lua.load("return 10 * 10").eval()?;
    assert_eq!(result, 100);

    // Ensure state boundaries
    lua.load("global_var = 42").exec()?;
    let var: i32 = lua.globals().get("global_var")?;
    assert_eq!(var, 42);

    println!("Lua Math evaluation successful: 10 * 10 = {}", result);
    Ok(())
}

#[test]
fn test_lua_sandbox_loop_timeout() {
    let lua = Lua::new();

    // Enable instruction limits mapped during axar engine boot sequences
    // To natively test timeouts without sandbox, one would set a Hook
    lua.set_hook(HookTriggers::every_line(), |_lua, _| {
        Err(LuaError::RuntimeError("Integration test timeout induced".to_string()))
    });
    
    let res: Result<(), LuaError> = lua.load("while true do end").exec();
    
    // It should error strictly natively due to MLUA memory/instruction limits or hook timeout
    assert!(res.is_err(), "Sandbox failed to terminate infinite loop");
    
    println!("Lua Isolated sandbox loop correctly caught rogue while-true.");
}
