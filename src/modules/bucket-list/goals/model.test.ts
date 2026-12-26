import {expect,it} from "vitest";
import {progress,parseNumber,overdue,type Goal} from "./model";
it("distinguishes unknown and zero, caps only the bar",()=>{
 expect(progress(null,12)).toBeNull();
 expect(progress(0,12)?.label).toBe("0/12");
 expect(progress(12,0)).toBeNull();
 expect(progress(14,12)).toEqual({label:"14/12",percent:100,ready:true});
 expect(progress(11.999,12)?.ready).toBe(false);
});
it("requires ungrouped numbers",()=>{
 expect(parseNumber("0")).toBe(0);
 expect(parseNumber("")).toBeNull();
 expect(parseNumber("1,5")).toBe(1.5);
 expect(parseNumber("1.000,2")).toBeNaN();
 expect(parseNumber("1e800")).toBeNaN();
});
it("compares civil dates only for active goals",()=>{
 const goal={state:"active",deadline_date:"2026-02-01"} as Goal;
 expect(overdue(goal,"2026-02-01")).toBe(false);
 expect(overdue(goal,"2026-02-02")).toBe(true);
 expect(overdue({...goal,state:"paused"},"2026-02-02")).toBe(false);
});
