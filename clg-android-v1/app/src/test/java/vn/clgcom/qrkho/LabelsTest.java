package vn.clgcom.qrkho;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.*;
public class LabelsTest {
    @Test public void validatesAndNormalizes(){
        assertEquals("00:11:22:33:44:55",Labels.mac("MAC:001122334455"));
        assertNull(Labels.mac("FFFFFFFFFFFF"));
        assertEquals("00X123",Labels.serial("S/N:00x123"));
        assertNull(Labels.serial("PWD:xyz123"));
        assertEquals("001x",Labels.password("Wi-Fi Password: 001x"));
        assertEquals("Kho CLG / 02",Labels.project("  Kho CLG / 02 "));
        assertNull(Labels.project("=SUM(1)"));
    }
    @Test public void detectsOneLabelAndPreservesExactPwd(){
        List<String> codes=Arrays.asList("0012345678","00:11:22:33:44:55","PWD:0XaBc123");
        Labels.Layout m=Labels.suggest(codes);
        assertNotNull(m);
        assertEquals(1,m.mac);
        Labels.Fields r=Labels.unpack(codes,m);
        assertNotNull(r);
        assertEquals("0012345678",r.serial);
        assertEquals("0XaBc123",r.pwd);
        assertNull(Labels.unpack(codes,new Labels.Layout(1,2)));
        assertNull(Labels.suggest(Arrays.asList("00:11:22:33:44:55","00:11:22:33:44:56","0012345678")));
    }
    @Test public void rescanRearmsButHoldingDoesNotSpam(){
        List<String> codes=Arrays.asList("0012345678","00:11:22:33:44:55","PWD:0XaBc123");
        Labels.Gate gate=new Labels.Gate();
        assertNull(gate.frame(codes));assertNotNull(gate.frame(codes));
        for(int i=0;i<9;i++)assertNull(gate.frame(Collections.singletonList(codes.get(1))));
        assertNull(gate.frame(codes));assertNull(gate.frame(codes));
        for(int i=0;i<3;i++)assertNull(gate.frame(Collections.emptyList()));
        assertNull(gate.frame(codes));assertNotNull(gate.frame(codes));assertNull(gate.frame(codes));
    }
}
