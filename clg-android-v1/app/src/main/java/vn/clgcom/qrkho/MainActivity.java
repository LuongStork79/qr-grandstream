package vn.clgcom.qrkho;

import android.Manifest;
import android.app.AlertDialog;
import android.app.KeyguardManager;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.hardware.camera2.CameraManager;
import android.os.*;
import android.text.InputType;
import android.view.*;
import android.widget.*;
import androidx.activity.ComponentActivity;
import androidx.activity.OnBackPressedCallback;
import androidx.annotation.NonNull;
import androidx.camera.core.*;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.camera.view.PreviewView;
import androidx.core.content.ContextCompat;
import androidx.core.content.FileProvider;
import com.google.common.util.concurrent.ListenableFuture;
import com.google.mlkit.vision.barcode.*;
import com.google.mlkit.vision.barcode.common.Barcode;
import com.google.mlkit.vision.common.InputImage;
import java.io.File;
import java.util.*;
import java.util.concurrent.*;

public final class MainActivity extends ComponentActivity {
    private static final int NAVY=Color.rgb(14,35,67),BLUE=Color.rgb(20,92,184),RED=Color.rgb(179,21,42),
        FG=Color.rgb(23,37,59),MUTED=Color.rgb(69,84,104),BG=Color.rgb(242,246,252);
    private static final int CAM_PERMISSION=100, KEY_CONFIRM=101;
    private final ExecutorService cameraThread=Executors.newSingleThreadExecutor();
    private final ExecutorService io=Executors.newSingleThreadExecutor();
    private final Handler ui=new Handler(Looper.getMainLooper());
    private final Labels.Gate gate=new Labels.Gate();
    private final List<Store.Row> visibleRows=new ArrayList<>();
    private Store store;
    private String project="";
    private String stateFilter="Tất cả";
    private LinearLayout root,body;
    private TextView topStatus,scanHint,scanCount,torch;
    private EditText search;
    private RowAdapter adapter;
    private int tab=0,scene=0,generation=0,batchSaved,batchDuplicate,fieldStep;
    private boolean busyDialog,torchOn,active;
    private String scannedMac,scannedSerial,scannedPwd;
    private ProcessCameraProvider cameraProvider;
    private Camera camera;
    private BarcodeScanner barcodeScanner;
    private Store.Row revealRow;
    private String lastSingle="";
    private boolean attemptCalibration;
    private boolean newestFirst=true;

    private final Runnable ticker=new Runnable(){
        int tick=0;
        @Override public void run(){
            if(!active)return;
            if(!project.isEmpty())refreshCounters();
            String ep=Sheet.endpoint(MainActivity.this);
            if(++tick%3==0&&!ep.isEmpty()){
                String issue=Sheet.config(MainActivity.this).getString("syncErr","");
                if((issue.isEmpty()||"NETWORK".equals(issue)||"BUSY".equals(issue))&&!store.pending(ep,1).isEmpty())Sheet.enqueue(MainActivity.this);
            }
            if(scene==0&&tab==0&&tick%3==0) refreshList();
            ui.postDelayed(this,1500);
        }
    };

    @Override public void onCreate(Bundle b){
        super.onCreate(b);
        getWindow().setStatusBarColor(NAVY);getWindow().setNavigationBarColor(NAVY);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        store=new Store(this);
        project=Sheet.config(this).getString("project","");
        getOnBackPressedDispatcher().addCallback(this,new OnBackPressedCallback(true){
            @Override public void handleOnBackPressed(){if(scene!=0)home(); else {setEnabled(false);getOnBackPressedDispatcher().onBackPressed();}}
        });
        home();
    }
    @Override protected void onResume(){
        super.onResume();active=true;ui.removeCallbacks(ticker);ui.post(ticker);
        if(scene!=0)getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if(!Sheet.endpoint(this).isEmpty()&&!store.pending(Sheet.endpoint(this),1).isEmpty())Sheet.enqueue(this);
    }
    @Override protected void onPause(){
        active=false;ui.removeCallbacks(ticker);setTorch(false);getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        super.onPause();
    }
    @Override protected void onDestroy(){
        ui.removeCallbacks(ticker);stopCamera();cameraThread.shutdown();io.shutdown();
        if(store!=null)store.close(); super.onDestroy();
    }

    private int dp(float n){return Math.round(n*getResources().getDisplayMetrics().density);}
    private LinearLayout column(){LinearLayout a=new LinearLayout(this);a.setOrientation(LinearLayout.VERTICAL);return a;}
    private LinearLayout row(){LinearLayout a=new LinearLayout(this);a.setOrientation(LinearLayout.HORIZONTAL);a.setGravity(Gravity.CENTER_VERTICAL);return a;}
    private TextView text(String value,int size,int color,boolean bold){
        TextView t=new TextView(this);t.setText(value);t.setTextSize(size);t.setTextColor(color);
        if(bold)t.setTypeface(Typeface.DEFAULT,Typeface.BOLD);
        return t;
    }
    private GradientDrawable box(int color,int radius){
        GradientDrawable d=new GradientDrawable();d.setColor(color);d.setCornerRadius(dp(radius));return d;
    }
    private Button btn(String name,int color,Runnable action){
        Button b=new Button(this); b.setText(name);b.setAllCaps(false);b.setTextColor(Color.WHITE);b.setTextSize(14);
        b.setPadding(dp(10),0,dp(10),0);b.setMinHeight(dp(46));b.setBackground(box(color,10));
        b.setOnClickListener(v->action.run());return b;
    }
    private void button(LinearLayout layout,Button b){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,dp(46));p.setMargins(0,dp(4),0,dp(4));layout.addView(b,p);
    }
    private void pad(View v,int x,int y){v.setPadding(dp(x),dp(y),dp(x),dp(y));}
    private LinearLayout card(LinearLayout parent){
        LinearLayout c=column();pad(c,14,12);c.setBackground(box(Color.WHITE,14));
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);p.setMargins(dp(12),dp(6),dp(12),dp(6));parent.addView(c,p);
        return c;
    }
    private void note(LinearLayout area,String value){TextView t=text(value,13,MUTED,false);t.setPadding(0,dp(5),0,dp(6));area.addView(t);}
    private void onUI(Runnable r){ if(!isDestroyed()&&!isFinishing())runOnUiThread(()->{if(!isDestroyed()&&!isFinishing())r.run();}); }

    private void root(){
        root=column();root.setBackgroundColor(BG);setContentView(root);
    }
    private void header(String title,String right,Runnable click){
        LinearLayout a=row(); pad(a,12,6);a.setBackgroundColor(NAVY);
        ImageView brand=new ImageView(this); brand.setImageResource(vn.clgcom.qrkho.R.drawable.launcher_brand);brand.setScaleType(ImageView.ScaleType.FIT_CENTER);brand.setContentDescription("Logo CLG");
        a.addView(brand,new LinearLayout.LayoutParams(dp(36),dp(36)));
        TextView t=text(title,19,Color.WHITE,true);t.setPadding(dp(8),0,0,0);a.addView(t,new LinearLayout.LayoutParams(0,dp(46),1));
        t.setGravity(Gravity.CENTER_VERTICAL); if(right!=null){Button b=btn(right,BLUE,click);a.addView(b,new LinearLayout.LayoutParams(-2,dp(42)));}
        root.addView(a);
    }
    private void home(){
        stopCamera();scene=0;busyDialog=false;getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        root(); header("CLG QR Kho",null,null); LinearLayout selector=card(root);
        TextView p=text(project.isEmpty()?"Chọn hoặc tạo dự án":project+"  ▾",17,BLUE,true);pad(p,0,7);p.setOnClickListener(v->chooseProject());selector.addView(p);
        p.setContentDescription("Dự án đang chọn. "+project);
        topStatus=text("",13,MUTED,false);selector.addView(topStatus);
        LinearLayout nav=row();pad(nav,12,3);
        String[] names={"Thiết bị","Báo cáo","Cài đặt"};
        for(int i=0;i<3;i++){
            final int index=i;Button b=btn(names[i],i==tab?BLUE:NAVY,()->{tab=index;home();});
            LinearLayout.LayoutParams q=new LinearLayout.LayoutParams(0,dp(42),1);q.setMargins(dp(3),0,dp(3),0);nav.addView(b,q);
        }
        root.addView(nav);
        body=column();root.addView(body,new LinearLayout.LayoutParams(-1,0,1));
        if(tab==0)devices();
        else if(tab==1)reports();
        else settings();
        refreshCounters();
    }
    private void chooseProject(){
        final List<String> proj=store.projects();
        if(!project.isEmpty()&&!proj.contains(project))proj.add(0,project);
        List<String> values=new ArrayList<>(proj);values.add("+ Dự án mới");
        new AlertDialog.Builder(this).setTitle("Chọn dự án").setItems(values.toArray(new String[0]),(d,i)->{
            if(i==proj.size())newProject();else changeProject(proj.get(i));
        }).setNegativeButton("Đóng",null).show();
    }
    private void newProject(){
        EditText e=new EditText(this);e.setSingleLine(true);e.setHint("Ví dụ: Kho CLG / 02");e.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(80)});
        AlertDialog d=new AlertDialog.Builder(this).setTitle("Tên hoặc mã dự án").setView(e).setNegativeButton("Hủy",null).setPositiveButton("Chọn",null).create();
        d.setOnShowListener(i->d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            String clean=Labels.project(e.getText().toString());if(clean==null){e.setError("Nhập 1–80 chữ hoặc số hợp lệ");return;}
            d.dismiss();changeProject(clean);
        }));d.show();
    }
    private void changeProject(String name){project=name;stateFilter="Tất cả";Sheet.config(this).edit().putString("project",name).apply();home();}
    private void refreshCounters(){
        if(project.isEmpty()){if(scene==0&&topStatus!=null)topStatus.setText("Chưa chọn dự án");return;}
        String ep=Sheet.endpoint(this);
        List<Store.Row> rows=store.rows(project);
        int sent=0,pending=0,conflicts=0;
        for(Store.Row r:rows){
            String status=r.state(ep);
            if(status.equals("Đã gửi"))sent++;
            else if(status.equals("Chờ gửi"))pending++;
            else if(status.equals("Trùng trên Sheet"))conflicts++;
        }
        if(scene==0&&topStatus!=null)topStatus.setText(ep.isEmpty()?"Thiết bị: "+rows.size()+"  ·  Chỉ lưu trên máy"
            :"Thiết bị: "+rows.size()+"  ·  Đã gửi: "+sent+"  ·  Chờ gửi: "+pending+"  ·  Trùng Sheet: "+conflicts);
        else if(scene==1&&scanCount!=null)scanCount.setText("Phiên: "+batchSaved+" đã lưu   •   "+batchDuplicate+" trùng   •   "+(ep.isEmpty()?"Chưa nối Sheet":pending+" chờ gửi"));
    }
    private void devices(){
        LinearLayout actions=card(body);
        button(actions,btn("Quét cả tem liên tục",BLUE,()->begin(1)));
        button(actions,btn("Quét từng mã / nhập tay",NAVY,()->begin(2)));
        search=new EditText(this);search.setHint("Tìm MAC hoặc S/N");search.setSingleLine(true);actions.addView(search);
        search.addTextChangedListener(new android.text.TextWatcher(){
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){refreshList();}
            public void afterTextChanged(android.text.Editable e){}
        });
        LinearLayout controls=row();
        Button filter=btn(stateFilter,NAVY,()->new AlertDialog.Builder(this).setTitle("Trạng thái")
          .setItems(new String[]{"Tất cả","Đã gửi","Chờ gửi","Chỉ lưu máy","Trùng trên Sheet"},(d,i)->{
              stateFilter=new String[]{"Tất cả","Đã gửi","Chờ gửi","Chỉ lưu máy","Trùng trên Sheet"}[i];home();
          }).show());
        controls.addView(filter,new LinearLayout.LayoutParams(0,dp(40),1));
        Button sort=btn(newestFirst?"Mới nhất":"Cũ nhất",BLUE,()->{newestFirst=!newestFirst;home();});
        LinearLayout.LayoutParams order=new LinearLayout.LayoutParams(0,dp(40),1);order.setMargins(dp(8),0,0,0);controls.addView(sort,order);actions.addView(controls);
        ListView list=new ListView(this);list.setDividerHeight(dp(1));adapter=new RowAdapter();
        list.setAdapter(adapter);
        list.setOnItemClickListener((parent,view,pos,id)->details(visibleRows.get(pos)));
        body.addView(list,new LinearLayout.LayoutParams(-1,0,1));refreshList();
    }
    private void refreshList(){
        if(scene!=0||tab!=0||adapter==null)return;
        visibleRows.clear();String q=search==null?"":search.getText().toString().trim().toUpperCase(Locale.ROOT);
        String qmac=q.replace(":","").replace("-","");String endpoint=Sheet.endpoint(this);
        if(!project.isEmpty())for(Store.Row r:store.rows(project)){
            boolean match=q.isEmpty()||r.serial.contains(q)||r.mac.contains(q)||(!qmac.isEmpty()&&r.mac.replace(":","").contains(qmac));
            if(match&&("Tất cả".equals(stateFilter)||stateFilter.equals(r.state(endpoint))))visibleRows.add(r);
        }
        if(!newestFirst)Collections.reverse(visibleRows);adapter.notifyDataSetChanged();
    }
    private final class RowAdapter extends BaseAdapter {
        public int getCount(){return visibleRows.size();}
        public Object getItem(int i){return visibleRows.get(i);}
        public long getItemId(int i){return visibleRows.get(i).id;}
        public View getView(int i,View convert,ViewGroup parent){
            LinearLayout line=convert instanceof LinearLayout?(LinearLayout)convert:column();line.removeAllViews();
            pad(line,16,9);line.setBackgroundColor(Color.WHITE);Store.Row r=visibleRows.get(i);
            line.addView(text(r.mac,16,FG,true));
            line.addView(text("S/N: "+r.serial+"   ·   "+Reports.date(r.epoch),13,MUTED,false));
            line.addView(text(r.state(Sheet.endpoint(MainActivity.this)),12,BLUE,true));
            return line;
        }
    }
    private void details(Store.Row r){
        AlertDialog.Builder d=new AlertDialog.Builder(this).setTitle(r.mac).setMessage("Dự án: "+r.project+"\nS/N: "+r.serial+"\nGiờ quét: "+Reports.date(r.epoch)+" (UTC+7)\n"+r.state(Sheet.endpoint(this))).setNegativeButton("Đóng",null);
        if(r.box!=null)d.setPositiveButton("Xem PWD",(v,i)->reveal(r));
        d.show();
    }
    private void reveal(Store.Row r){
        KeyguardManager manager=getSystemService(KeyguardManager.class);
        if(manager==null||!manager.isDeviceSecure()){toast("Bật khóa màn hình Android để xem PWD.");return;}
        Intent confirm=manager.createConfirmDeviceCredentialIntent("Xác thực để xem PWD","Chỉ xem trên máy này");
        if(confirm!=null){revealRow=r;startActivityForResult(confirm,KEY_CONFIRM);}else toast("Không mở được màn hình xác thực.");
    }
    @Override protected void onActivityResult(int code,int result,Intent data){
        super.onActivityResult(code,result,data);
        if(code==KEY_CONFIRM){Store.Row r=revealRow;revealRow=null;
            if(result==RESULT_OK&&r!=null)try{
                AlertDialog d=new AlertDialog.Builder(this).setTitle("PWD thiết bị").setMessage(r.password()).setPositiveButton("Đóng",null).create();
                if(d.getWindow()!=null)d.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
                d.show();
                if(d.getWindow()!=null)d.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
            }catch(Exception e){toast("Không đọc được PWD đã lưu.");}
        }
    }

    private void reports(){
        LinearLayout c=card(body);
        c.addView(text("Báo cáo theo dự án",18,FG,true));
        note(c,"PDF phân trang và CSV có MAC, S/N, giờ quét, trạng thái gửi. Chỉ lấy các dòng trên Android này; không xuất PWD.");
        button(c,btn("Xuất báo cáo PDF",BLUE,()->export(true)));
        button(c,btn("Xuất danh sách CSV",NAVY,()->export(false)));
    }
    private void export(boolean pdf){
        if(project.isEmpty()){chooseProject();return;} String p=project,ep=Sheet.endpoint(this);
        List<Store.Row> rows=store.rows(p);
        if(rows.isEmpty()){toast("Dự án chưa có thiết bị.");return;}
        io.execute(()->{try{
            File file=Reports.create(this,p,rows,ep,pdf);
            onUI(()->{
                android.net.Uri uri=FileProvider.getUriForFile(this,getPackageName()+".files",file);
                Intent s=new Intent(Intent.ACTION_SEND).setType(pdf?"application/pdf":"text/csv").putExtra(Intent.EXTRA_STREAM,uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                s.setClipData(ClipData.newUri(getContentResolver(),"Báo cáo CLG",uri));
                startActivity(Intent.createChooser(s,"Lưu hoặc chia sẻ báo cáo"));
            });
        }catch(Exception e){onUI(()->toast("Chưa tạo được file báo cáo."));}});
    }

    private void settings(){
        LinearLayout c=card(body);
        c.addView(text("Google Sheets",18,FG,true));
        note(c,Sheet.endpoint(this).isEmpty()?"Chưa kết nối Sheet. Thiết bị được lưu trên máy trước."
            :"Đã cấu hình. Đồng bộ chạy khi Android có mạng; quyền xem Sheet không thay đổi.");
        String err=Sheet.config(this).getString("syncErr","");
        if(!err.isEmpty())note(c,reason(err));
        button(c,btn("Kết nối Google Sheet",BLUE,this::configure));
        if(!Sheet.endpoint(this).isEmpty()){
            button(c,btn("Gửi lại các dòng đang chờ",NAVY,()->{Sheet.config(this).edit().remove("syncErr").apply();Sheet.enqueue(this);toast("Đã lên lịch đồng bộ.");}));
            button(c,btn("Ngừng đồng bộ",RED,()->new AlertDialog.Builder(this).setTitle("Ngừng đồng bộ?")
                .setMessage("Giữ thiết bị đã lưu trên máy. Không xóa dòng nào trên Sheet.").setNegativeButton("Hủy",null)
                .setPositiveButton("Ngừng",(d,i)->{Sheet.remove(this);home();}).show()));
        }
    }
    private String reason(String code){
        switch(code){
            case "UNAUTHORIZED":return "Khóa gửi dữ liệu không đúng hoặc đã đổi.";
            case "SCHEMA":return "Hàng tiêu đề trên Sheet không đúng mẫu.";
            case "SETUP":return "Apps Script chưa được cấu hình đầy đủ.";
            case "KEYSTORE":return "Không đọc được khóa trên Android. Vui lòng kết nối lại.";
            case "REDIRECT":return "Địa chỉ chuyển hướng không phải cổng Google được phép.";
            default:return "Chưa đồng bộ hết. Kiểm tra mạng và thử lại.";
        }
    }
    private void configure(){
        LinearLayout area=column();pad(area,18,8);
        EditText url=new EditText(this);url.setHint("https://script.google.com/macros/s/…/exec");
        url.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_URI);url.setSingleLine(true);url.setText(Sheet.endpoint(this));area.addView(url);
        EditText token=new EditText(this);token.setHint("Khóa SYNC_TOKEN");token.setSingleLine(true);token.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);area.addView(token);
        CheckBox confirm=new CheckBox(this);confirm.setText("Tôi xác nhận Sheet riêng tư và chỉ người được phép xem PWD mới có quyền truy cập.");area.addView(confirm);
        TextView status=text("",13,RED,false);area.addView(status);
        AlertDialog d=new AlertDialog.Builder(this).setTitle("Kết nối Google Sheet").setView(area).setNegativeButton("Đóng",null).setPositiveButton("Kiểm tra và kết nối",null).create();
        d.setOnShowListener(ignored->d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
            String ep=Sheet.normalizeEndpoint(url.getText().toString()),tk=token.getText().toString().trim();
            if(ep==null){url.setError("Dán URL /exec của Google");return;}
            if(!Labels.token(tk)){token.setError("Khóa cần đúng 43 ký tự");return;}
            if(!confirm.isChecked()){status.setText("Vui lòng xác nhận quyền xem dữ liệu.");return;}
            d.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(false);status.setText("Đang kiểm tra Google Sheets…");
            io.execute(()->{
                try{
                    Sheet.Reply response=Sheet.request(ep,tk,null);
                    onUI(()->{
                        if(!d.isShowing())return;
                        if(response.ok){try{Sheet.connect(this,ep,tk);token.setText("");d.dismiss();home();toast("Đã kết nối Sheet.");}
                            catch(Exception e){status.setText("Không lưu được khóa trong Android Keystore.");d.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(true);}}
                        else {status.setText(reason(response.code));d.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(true);}
                    });
                }catch(Exception e){onUI(()->{if(d.isShowing()){status.setText("Chưa kết nối được. Kiểm tra mạng hoặc URL.");d.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(true);}});}
            });
        }));d.show();
    }

    private void begin(int mode){
        if(project.isEmpty()){chooseProject();return;}
        scene=mode;batchSaved=batchDuplicate=fieldStep=0;gate.reset();attemptCalibration=false;busyDialog=false;
        scannedMac=scannedSerial=scannedPwd=null;lastSingle="";
        if(ContextCompat.checkSelfPermission(this,Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED){scanScreen();startCamera();}
        else requestPermissions(new String[]{Manifest.permission.CAMERA},CAM_PERMISSION);
    }
    @Override public void onRequestPermissionsResult(int request,@NonNull String[] names,@NonNull int[] results){
        super.onRequestPermissionsResult(request,names,results);
        if(request!=CAM_PERMISSION||scene==0)return;
        scanScreen();
        if(results.length>0&&results[0]==PackageManager.PERMISSION_GRANTED)startCamera();
        else {
            scanHint.setText("Chưa có quyền Camera. Có thể chọn nhập tay.");
            if(scene==1)toast("Cần quyền Camera để quét cả tem.");
        }
    }
    private PreviewView previewView;
    private void scanScreen(){
        root();getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        header(scene==1?"Quét liên tục · "+project:"Quét từng mã", "Xong",this::home);
        scanCount=text("",14,BLUE,true);pad(scanCount,14,7);root.addView(scanCount);
        FrameLayout cameraFrame=new FrameLayout(this);cameraFrame.setBackgroundColor(Color.BLACK);
        previewView=new PreviewView(this);previewView.setScaleType(PreviewView.ScaleType.FIT_CENTER);
        cameraFrame.addView(previewView,new FrameLayout.LayoutParams(-1,-1));
        cameraFrame.addView(new ScanOverlay(this,scene==1),new FrameLayout.LayoutParams(-1,-1));
        root.addView(cameraFrame,new LinearLayout.LayoutParams(-1,0,1));
        scanHint=text(scene==1?"Đưa cả ba mã trên một tem vào khung. Giữ tem cùng chiều.":"Đưa mã MAC vào dải vàng.",14,FG,true);
        pad(scanHint,12,9);root.addView(scanHint);
        LinearLayout controls=row();pad(controls,10,4);
        torch=text("Đèn",16,BLUE,true);pad(torch,10,10);torch.setOnClickListener(v->setTorch(!torchOn));controls.addView(torch);
        Button manual=btn(scene==1?"Quét từng mã":"Nhập tay",BLUE,()->{
            if(scene==1){stopCamera();begin(2);}else enterManual();
        });
        controls.addView(manual,new LinearLayout.LayoutParams(0,dp(44),1));
        if(scene==1){
            Button reset=btn("Đổi mẫu",NAVY,()->{
                attemptCalibration=true;gate.reset();hint("Đưa tem mẫu của loại mới vào khung để xác nhận.");
            });LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-2,dp(44));lp.setMargins(dp(6),0,0,0);controls.addView(reset,lp);
        }else{
            Button reset=btn("Làm lại",NAVY,this::resetSingle);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-2,dp(44));lp.setMargins(dp(6),0,0,0);controls.addView(reset,lp);
        }
        root.addView(controls);refreshCounters();
    }
    private void startCamera(){
        final int launch=++generation;
        if(ContextCompat.checkSelfPermission(this,Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED)return;
        ListenableFuture<ProcessCameraProvider> future=ProcessCameraProvider.getInstance(this);
        future.addListener(()->{
            if(launch!=generation||scene==0)return;
            try{
                cameraProvider=future.get();
                Preview preview=new Preview.Builder().build();preview.setSurfaceProvider(previewView.getSurfaceProvider());
                ImageAnalysis analysis=new ImageAnalysis.Builder().setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setTargetResolution(new android.util.Size(1280,720)).build();
                BarcodeScannerOptions opts=new BarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE,Barcode.FORMAT_CODE_128,
                    Barcode.FORMAT_CODE_39,Barcode.FORMAT_CODE_93,Barcode.FORMAT_EAN_13,Barcode.FORMAT_EAN_8,
                    Barcode.FORMAT_ITF,Barcode.FORMAT_DATA_MATRIX).build();
                barcodeScanner=BarcodeScanning.getClient(opts);
                final BarcodeScanner scanner=barcodeScanner;
                analysis.setAnalyzer(cameraThread,proxy->frame(proxy,scanner,launch));
                cameraProvider.unbindAll();
                camera=cameraProvider.bindToLifecycle(this,CameraSelector.DEFAULT_BACK_CAMERA,preview,analysis);
                torch.setVisibility(camera.getCameraInfo().hasFlashUnit()?View.VISIBLE:View.GONE);
            }catch(Exception e){hint("Không mở được camera. Chọn nhập tay nếu cần.");}
        },ContextCompat.getMainExecutor(this));
    }
    @androidx.camera.core.ExperimentalGetImage
    private void frame(ImageProxy proxy,BarcodeScanner scanner,int launch){
        if(proxy.getImage()==null){proxy.close();return;}
        int rotation=proxy.getImageInfo().getRotationDegrees();
        int width=rotation%180==0?proxy.getWidth():proxy.getHeight(),height=rotation%180==0?proxy.getHeight():proxy.getWidth();
        try{
            InputImage frame=InputImage.fromMediaImage(proxy.getImage(),rotation);
            scanner.process(frame).addOnSuccessListener(ContextCompat.getMainExecutor(this),barcodes->{
                if(launch==generation&&active&&scene!=0&&!busyDialog)onCodes(barcodes,width,height);
            }).addOnCompleteListener(job->proxy.close());
        }catch(RuntimeException e){proxy.close();}
    }
    private void onCodes(List<Barcode> barcodes,int width,int height){
        List<Barcode> useful=new ArrayList<>();
        for(Barcode code:barcodes){
            Rect r=code.getBoundingBox();String v=code.getRawValue();
            if(r==null||v==null||v.isEmpty()||v.length()>160)continue;
            if(r.centerX()<width*.07||r.centerX()>width*.93)continue;
            if(scene==1&&(r.centerY()<height*.10||r.centerY()>height*.90))continue;
            if(scene==2&&(r.centerY()<height*.33||r.centerY()>height*.67))continue;
            useful.add(code);
        }
        useful.sort(Comparator.comparingInt(c->Objects.requireNonNull(c.getBoundingBox()).centerY()));
        // Sort columns only inside each row, leaving vertically stacked labels top-to-bottom.
        List<String> values=new ArrayList<>();
        for(int i=0;i<useful.size();){
            int j=i+1,y=Objects.requireNonNull(useful.get(i).getBoundingBox()).centerY();
            while(j<useful.size()&&Objects.requireNonNull(useful.get(j).getBoundingBox()).centerY()-y<height*.055)j++;
            List<Barcode> line=new ArrayList<>(useful.subList(i,j));
            line.sort(Comparator.comparingInt(c->Objects.requireNonNull(c.getBoundingBox()).centerX()));
            for(Barcode b:line)values.add(b.getRawValue());i=j;
        }
        if(scene==1){
            List<String> stable=gate.frame(values);
            if(stable!=null)acceptBatch(stable);
        }else if(scene==2){
            if(values.isEmpty()){lastSingle="";return;}
            if(values.size()==1&&!values.get(0).equals(lastSingle)){lastSingle=values.get(0);acceptSingle(values.get(0));}
        }
    }
    private String templateKey(){return "layout."+Labels.projectKey(project);}
    private void acceptBatch(List<String> values){
        int slot=Labels.macSlot(values);
        if(slot<0){hint("Chưa nhận chắc chắn MAC. Chỉ đặt một tem trong khung.");return;}
        String mac=Labels.mac(values.get(slot));
        if(store.exists(project,mac)){duplicate(mac);return;}
        Labels.Layout existing=Labels.Layout.parse(Sheet.config(this).getString(templateKey(),""));
        if(!attemptCalibration){
            Labels.Fields f=Labels.unpack(values,existing);
            if(f!=null){save(f);return;}
        }
        Labels.Layout suggested=Labels.suggest(values);
        if(suggested==null){hint("Không xác định được S/N. Dùng quét từng mã.");return;}
        calibrate(values,suggested);
    }
    private void calibrate(List<String> values,Labels.Layout initial){
        final Labels.Layout[] current={initial};busyDialog=true;setTorch(false);
        AlertDialog d=new AlertDialog.Builder(this).setTitle("Xác nhận mẫu tem")
            .setMessage(calibrationText(values,current[0])).setNegativeButton("Bỏ qua",null)
            .setNeutralButton("Đổi S/N ↔ PWD",null).setPositiveButton("Xác nhận và lưu",null).create();
        d.setOnDismissListener(v->busyDialog=false);
        d.setOnShowListener(v->{
            d.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(Labels.unpack(values,current[0])!=null);
            d.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener(b->{
                current[0]=new Labels.Layout(current[0].mac,current[0].pwd());d.setMessage(calibrationText(values,current[0]));
                d.getButton(AlertDialog.BUTTON_POSITIVE).setEnabled(Labels.unpack(values,current[0])!=null);
            });
            d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(b->{
                Labels.Fields f=Labels.unpack(values,current[0]);if(f==null)return;
                Sheet.config(this).edit().putString(templateKey(),current[0].encode()).apply();
                attemptCalibration=false;d.dismiss();save(f);
            });
        });d.show();
    }
    private String calibrationText(List<String> values,Labels.Layout layout){
        String serial=Labels.serial(values.get(layout.serial));
        return "MAC: "+Labels.mac(values.get(layout.mac))+"\nS/N dự kiến: "+(serial==null?"không hợp lệ":serial)
            +"\nĐối chiếu S/N với tem thật. Mẫu sẽ tự lưu cho các tem cùng chiều, cùng bố cục.";
    }
    private void acceptSingle(String value){
        if(fieldStep==0){
            String mac=Labels.mac(value);if(mac==null){hint("Mã này không phải MAC hợp lệ.");return;}
            if(store.exists(project,mac)){duplicate(mac);return;}
            scannedMac=mac;fieldStep=1;hint("Đã nhận MAC. Đưa riêng mã S/N vào dải vàng.");
        }else if(fieldStep==1){
            String serial=Labels.serial(value);if(serial==null||scannedMac.equals(Labels.mac(serial))){hint("S/N không hợp lệ hoặc mã MAC còn trong dải vàng.");return;}
            scannedSerial=serial;fieldStep=2;hint("Đã nhận S/N. Đưa riêng mã PWD vào dải vàng, hoặc nhập tay để bỏ qua PWD.");
        }else if(fieldStep==2){
            String pwd=Labels.password(value);if(pwd==null||scannedMac.equals(Labels.mac(pwd))||scannedSerial.equalsIgnoreCase(pwd)){hint("Chưa nhận được PWD khác MAC và S/N.");return;}
            scannedPwd=pwd;enterManual();
        }
    }
    private void resetSingle(){scannedMac=scannedSerial=scannedPwd=null;fieldStep=0;lastSingle="";hint("Đưa riêng mã MAC vào dải vàng.");}
    private void enterManual(){
        if(scene!=2||busyDialog)return;busyDialog=true;setTorch(false);
        LinearLayout area=column();pad(area,18,5);
        EditText m=new EditText(this);m.setHint("MAC");m.setSingleLine(true);m.setText(scannedMac);area.addView(m);
        EditText s=new EditText(this);s.setHint("S/N");s.setSingleLine(true);s.setText(scannedSerial);area.addView(s);
        EditText p=new EditText(this);p.setHint("PWD nếu có");p.setSingleLine(true);p.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);p.setText(scannedPwd);area.addView(p);
        AlertDialog d=new AlertDialog.Builder(this).setTitle("Kiểm tra thiết bị").setView(area).setNegativeButton("Hủy",null).setPositiveButton("Lưu",null).create();
        d.setOnDismissListener(v->{busyDialog=false;scannedPwd=null;});
        d.setOnShowListener(v->d.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(b->{
            String mac=Labels.mac(m.getText().toString()),serial=Labels.serial(s.getText().toString()),raw=p.getText().toString();
            String pwd=raw.isEmpty()?null:Labels.password(raw);
            if(mac==null){m.setError("MAC không hợp lệ");return;}if(serial==null||mac.equals(Labels.mac(serial))){s.setError("S/N không hợp lệ");return;}
            if(!raw.isEmpty()&&(pwd==null||mac.equals(Labels.mac(pwd))||serial.equalsIgnoreCase(pwd))){p.setError("PWD không hợp lệ hoặc trùng mã khác");return;}
            d.dismiss();resetSingle();save(new Labels.Fields(mac,serial,pwd));
        }));d.show();
    }
    private void duplicate(String mac){
        batchDuplicate++;hint("MAC trùng trong dự án: "+mac+". Không lưu thêm.");if(scanHint!=null)scanHint.setTextColor(RED);vibrate(true);refreshCounters();
    }
    private void save(Labels.Fields f){
        try{
            if(!store.insert(project,f)){duplicate(f.mac);return;}
            batchSaved++;hint("Đã lưu "+f.mac+". Đưa tem tiếp theo vào khung.");
            vibrate(false);refreshCounters();Sheet.enqueue(this);
        }catch(Exception e){hint("Không lưu được thiết bị. Kiểm tra dung lượng và khóa máy.");vibrate(true);}
    }
    private void hint(String text){if(scanHint!=null){scanHint.setTextColor(FG);scanHint.setText(text);}}
    private void vibrate(boolean warn){
        Vibrator v=getSystemService(Vibrator.class);
        if(v==null||!v.hasVibrator())return;
        if(warn)v.vibrate(VibrationEffect.createWaveform(new long[]{0,65,65,65},-1));
        else v.vibrate(VibrationEffect.createOneShot(45,VibrationEffect.DEFAULT_AMPLITUDE));
    }
    private void setTorch(boolean on){
        torchOn=on;if(camera!=null&&camera.getCameraInfo().hasFlashUnit())camera.getCameraControl().enableTorch(on);
        if(torch!=null)torch.setText(on?"Tắt đèn":"Bật đèn");
    }
    private void stopCamera(){
        generation++;setTorch(false);camera=null;
        if(cameraProvider!=null)cameraProvider.unbindAll();
        if(barcodeScanner!=null){barcodeScanner.close();barcodeScanner=null;}
    }
    private void toast(String message){Toast.makeText(this,message,Toast.LENGTH_SHORT).show();}
}
